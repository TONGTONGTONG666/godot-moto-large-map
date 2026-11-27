shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://assets/weather/ground_finish.gdshaderinc"

uniform float weather_rainfall : hint_range(0.0, 1.0) = 0.0;
#include "res://assets/coast/harbor_ground.gdshaderinc"

uniform int surface_kind; // 沥青、路肩、标线、人行道、停车带、站前广场。
uniform sampler2D asphalt : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D asphalt_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D asphalt_roughness : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D gravel : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D gravel_normal_map : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D gravel_roughness_map : hint_default_white, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D scrub : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D scrub_normal_map : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec4 paint : source_color = vec4(0.8, 0.77, 0.67, 1.0);
uniform bool textured_walk;
uniform float coast_sunlight = 1.0;

varying vec3 position_world;
varying vec3 normal_world;
varying vec2 slab_position;

void vertex() {
	position_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	normal_world = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	slab_position = VERTEX.xz;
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
	vec2 at = position_world.xz;
	vec3 normal = normalize(normal_world);
	float footprint = ride_ground_footprint(at);
	float relief_fade = ride_ground_relief(footprint);
	float across = UV2.x; // Outer edge at |1|. For the shoulder this is 0 at the asphalt.
	float finish = clamp(UV2.y, 0.0, 1.0);
	float grain = ride_ground_noise(at * 6.9, footprint * 6.9);
	float mottling = ride_ground_noise(at * 0.51 + vec2(18.0, 7.0), footprint * 0.51);
	float broad = ride_ground_noise(at * 0.052, footprint * 0.052);
	vec3 color;
	float roughness;
	float permeability = 0.04;
	float edge = ride_frayed_edge(abs(across), mottling, grain);
	float track = 0.0;
	vec2 relief = vec2(0.0);
	vec2 stone_uv = at * 0.68;
	if (surface_kind == 1 || surface_kind == 4) {
		vec3 meadow = texture(scrub, at * 0.19).rgb * ride_scrub_tint(at);
		meadow = harbor_meadow(scrub, at, meadow, harbor_ground_weight(at));
		vec3 stones = texture(gravel, stone_uv).rgb * vec3(0.91, 0.83, 0.72) * (0.87 + broad * 0.22);
		float stone_roughness = 0.82 + texture(gravel_roughness_map, stone_uv).r * 0.14;
		float verge = smoothstep(0.21, 0.99, across + (mottling - 0.5) * 0.37 + (grain - 0.5) * 0.17);
		verge = mix(verge, 1.0, smoothstep(0.82, 1.0, across));
		float paved = 0.0;
		if (surface_kind == 4) {
			paved = 1.0 - smoothstep(0.46, 0.90, across + (mottling - 0.5) * 0.34);
			vec3 paving = ride_asphalt_scan(asphalt, at * 0.25, footprint);
			stones = mix(stones, paving * vec3(0.78, 0.76, 0.72), paved);
			stone_roughness = mix(stone_roughness, 0.76, paved);
			verge *= smoothstep(0.64, 0.92, across);
		} else {
			verge = 1.0 - (1.0 - verge) * finish;
		}
		color = mix(stones, meadow, verge);
		roughness = mix(stone_roughness, 0.94, verge);
		permeability = mix(0.82, 0.95, verge) - paved * 0.65;
		edge = (1.0 - verge) * (1.0 - smoothstep(0.0, 0.60, across));
		if (relief_fade > 0.0) {
			vec2 stone = ride_ground_scan_normal(gravel_normal_map, stone_uv);
			vec2 scrub_relief = ride_ground_scan_normal(scrub_normal_map, at * 0.19);
			relief = mix(stone * 0.52, scrub_relief * 0.42, verge);
			relief *= 1.0 - paved * 0.48;
		}
	} else if (surface_kind == 2) {
		float opaque = ride_paint_coverage(at, footprint, mottling, grain);
		vec3 substrate = ride_asphalt_scan(asphalt, at * 0.34, footprint) * 0.70;
		color = mix(substrate, paint.rgb * (0.77 + grain * 0.15), opaque);
		roughness = mix(0.86, 0.74, opaque);
		permeability = mix(0.09, 0.38, opaque);
		track = 0.35;
	} else if (surface_kind == 3 || surface_kind == 5) {
		bool plaza = surface_kind == 5;
		// 远处逐渐淡化接缝和砂粒，避免道路移动时出现闪烁。
		vec2 grid = plaza ? at / 1.8 : vec2(0.5, UV2.y / 1.8);
		vec2 joint_distance = .5 - abs(fract(grid) - .5);
		vec2 antialias = fwidth(grid);
		vec2 joints = 1.0 - smoothstep(vec2(.005), vec2(.016) + antialias * .58, joint_distance);
		float seam = (plaza ? max(joints.x, joints.y) : joints.y) * (1.0 - smoothstep(.065, .24, footprint));
		float dust = texture(gravel, at * 1.37).r;
		float outer = plaza ? max(abs(slab_position.x), abs(slab_position.y)) * 2.0 : abs(across);
		float worn = smoothstep(.69, .99, outer + (mottling - .5) * .16);
		float panel = plaza || textured_walk ? ride_weather_hash(floor(grid)) : .5;
		if (plaza) {
			float alignment = abs(abs(slab_position.x + (mottling - .5) * .004) - .032);
			track = (1.0 - smoothstep(.004, .015, alignment))
				* (1.0 - smoothstep(.25, .45, abs(slab_position.y))) * (.11 + broad * .16);
		}
		color = (plaza ? COLOR.rgb : paint.rgb) * (.80 + dust * .30 + mottling * .12)
			* (1.0 - seam * .36 - worn * (textured_walk || plaza ? .19 : .09) - track * .32)
			* (.95 + panel * .10);
		roughness = clamp(.79 + dust * .13 + worn * .07 - track * .14, .74, .96);
		permeability = 0.56;
		if (relief_fade > 0.0) {
			relief = ride_ground_scan_normal(gravel_normal_map, at * 1.37) * .23;
		}
	} else {
		vec2 uv = at * 0.25;
		vec3 scan = ride_asphalt_scan(asphalt, uv, footprint);
		color = scan * paint.rgb * (0.90 + broad * 0.13 + mottling * 0.15);
		vec2 road = mat2(vec2(0.932, 0.362), vec2(-0.362, 0.932)) * at;
		vec2 repair = ride_repair_mask(road, mottling, grain, footprint);
		track = (1.0 - smoothstep(0.025, 0.135, abs(abs(abs(across) - 0.50 + (broad - 0.5) * 0.045) - 0.17))) * finish;
		color *= 1.0 - repair.x * (0.21 + mottling * 0.15) - repair.y * 0.26 - track * (0.07 + mottling * 0.08);
		if (edge > 0.001) {
			vec3 stones = texture(gravel, stone_uv).rgb * vec3(0.83, 0.74, 0.63);
			color = mix(color, stones, edge * finish * (0.36 + grain * 0.35));
		}
		float facet = smoothstep(0.77, 0.98, ride_weather_hash(floor(at * 115.0)))
			* (1.0 - smoothstep(0.002, 0.009, footprint));
		roughness = 0.73 + texture(asphalt_roughness, uv).r * 0.14 - repair.x * 0.033 - track * 0.05 - facet * 0.21;
		roughness = mix(roughness, 0.94, edge * finish * 0.51);
		permeability += edge * finish * 0.28;
		if (relief_fade > 0.0) {
			uv.x += 0.20 * (1.0 - ride_asphalt_scan_weight(uv.x));
			relief = ride_ground_scan_normal(asphalt_normal, uv) * 0.52;
		}
	}

	float drain = surface_kind == 0 ? max(edge, smoothstep(0.54, 0.99, abs(across)) * 0.69) : edge;
	vec3 weather = ride_ground_weather(at, normal.y, footprint, mottling, grain, permeability,
		drain, track, color, roughness);
	relief = relief * ride_weather_relief(weather) + vec2(grain - 0.5, mottling - 0.5) * weather.y * 0.034;
	if (weather_rainfall > 0.05 && weather.y > 0.15 && footprint < 0.048) {
		relief += puddle_rings(at, TIME)
			* ((1.0 - smoothstep(0.012, 0.048, footprint)) * weather.y * weather_rainfall * 0.087);
	}
	NORMAL = normalize(mat3(VIEW_MATRIX) * ride_ground_normal(normal, relief * relief_fade));
	float cloud = ride_weather_noise((at + TIME * vec2(1.34, 0.57)) * 0.012);
	ALBEDO = color * mix(1.0, mix(0.78, 1.06, smoothstep(0.2, 0.8, cloud)), coast_sunlight);
	ROUGHNESS = roughness;
	SPECULAR = mix(mix(0.42, 0.29, permeability), 0.50,
		smoothstep(0.0, 0.80, weather.y) * (1.0 - weather.z));
	CLEARCOAT = ride_ground_coat(weather, permeability, grain);
	CLEARCOAT_ROUGHNESS = ride_ground_coat_roughness(weather, footprint, grain);
}
