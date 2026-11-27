shader_type spatial;
render_mode cull_disabled, diffuse_burley;

#include "res://assets/weather/surface.gdshaderinc"

uniform float snow_height = 0.42;
uniform float coast_sunlight = 1.0;
varying vec3 ground_at;
varying vec3 plant_normal;
varying float height_on_plant;

void vertex() {
	ground_at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	plant_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	height_on_plant = VERTEX.y;
	float tip = smoothstep(0.025, max(snow_height, 0.25), VERTEX.y);
	float wind = sin(dot(ground_at.xz, vec2(0.39, 0.19)) + TIME * 1.65);
	VERTEX.xz += vec2(0.034, 0.016) * tip * (wind + 0.31 * sin(TIME * 2.43 + ground_at.z));
	if (UV.x > 1.5 && INSTANCE_ID % 13 != 0) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	vec3 foliage = pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2));
	float sunward = max(normalize(plant_normal).y, 0.0);
	float wet = weather_surface_state.x;
	float snow = weather_surface_state.y;
	float exposing = smoothstep(snow_height * 0.45, snow_height, height_on_plant);
	float coating = 0.0;
	if (snow > 0.0001) {
		float clumps = ride_weather_noise(ground_at.xz * 1.5 + ground_at.y * 0.62);
		coating = snow * exposing * smoothstep(0.35, 0.94, sunward + (clumps - 0.55) * 0.64) * 0.76;
	}
	ALBEDO = mix(foliage * (1.0 - wet * 0.18), vec3(0.60, 0.69, 0.74), coating);
	ROUGHNESS = mix(0.9 - wet * 0.26, 0.86, coating);
	SPECULAR = 0.24 + wet * 0.16;
	BACKLIGHT = sqrt(foliage) * vec3(0.54, 0.57, 0.20) * (0.14 + 0.86 * coast_sunlight)
		* (0.32 + 0.68 * exposing) * (1.0 - coating);
}
