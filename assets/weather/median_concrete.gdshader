shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://assets/weather/ground_finish.gdshaderinc"

uniform sampler2D concrete_scan : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
varying vec3 barrier_world;
varying vec3 barrier_normal;

void vertex() {
	barrier_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	barrier_normal = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	vec2 at = barrier_world.xz;
	float top = clamp(normalize(barrier_normal).y, 0.0, 1.0);
	float height = UV2.x;
	float station = UV2.y;
	vec2 surface_uv = mix(vec2(station * 0.56, barrier_world.y * 0.75), at * 0.56, top);
	float aggregate = dot(texture(concrete_scan, surface_uv).rgb, vec3(0.21, 0.72, 0.07));
	float footprint = ride_ground_footprint(at);
	float mottle = ride_ground_noise(vec2(station * 0.84, barrier_world.y * 2.4), footprint * 0.84);

	float panel = station / 4.75;
	float end_gap = abs(fract(panel) - 0.5);
	float reveal = 1.0 - smoothstep(0.002, 0.006 + fwidth(panel) * 0.8, end_gap);
	reveal *= 1.0 - smoothstep(0.08, 0.48, footprint);
	float streak = exp(-end_gap * 46.0) * (1.0 - top) * (1.0 - height * 0.76);
	float splash = (1.0 - smoothstep(0.03, 0.40, height)) * mix(0.26, 0.66, mottle);
	vec3 concrete = vec3(0.31, 0.302, 0.276) * (0.79 + aggregate * 0.24 + mottle * 0.12);
	concrete = mix(concrete, vec3(0.157, 0.142, 0.118), splash);
	concrete *= (1.0 - reveal * 0.59 - streak * 0.19) * (0.88 + 0.12 * top);

	float wet = weather_surface_state.x;
	concrete *= 1.0 - wet * mix(0.14, 0.42, mottle * 0.67 + splash * 0.33);
	float snow = weather_surface_state.y;
	if (snow > 0.0001 && top > 0.5) {
		vec2 drift = ride_snow_drift(at, snow);
		concrete = mix(concrete, ride_snow_powder(drift.y), snow * (0.27 + drift.x * 0.54));
	}
	ALBEDO = concrete;
	ROUGHNESS = mix(0.86 + mottle * 0.08, 0.59, wet * 0.65);
	SPECULAR = 0.34;
}
