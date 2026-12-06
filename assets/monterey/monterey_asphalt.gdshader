shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://assets/weather/ground_finish.gdshaderinc"

uniform sampler2D pavement : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D pavement_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D pavement_roughness : repeat_enable, filter_linear_mipmap_anisotropic;
uniform float weather_rainfall = 0.0;
uniform float night_level = 0.0;
varying vec3 world_position;
varying float grade;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	grade = abs(normalize(MODEL_NORMAL_MATRIX * NORMAL).y);
}

void fragment() {
	vec2 at = world_position.xz;
	vec2 uv = at * 0.42;
	vec3 color = texture(pavement, uv).rgb * 0.86;
	float roughness = mix(0.61, 0.92, texture(pavement_roughness, uv).r);
	float footprint = ride_ground_footprint(at);
	float mottling = ride_ground_noise(at * 0.58, footprint * 0.58);
	float grit = ride_ground_noise(at * 5.4, footprint * 5.4);
	vec3 wet = ride_ground_weather(at, grade, footprint, mottling, grit,
		0.035, 0.22, 0.0, color, roughness);
	vec3 normal_map = texture(pavement_normal, uv).rgb;
	if (wet.y > 0.02 && weather_rainfall > 0.0) {
		normal_map.xy += sin(at * 8.0 + TIME * 4.0) * (wet.y * weather_rainfall * 0.018);
	}
	ALBEDO = color;
	ROUGHNESS = clamp(roughness - night_level * (0.10 + mottling * 0.07), 0.03, 1.0);
	NORMAL_MAP = normal_map;
	NORMAL_MAP_DEPTH = 0.68 * ride_weather_relief(wet);
	SPECULAR = mix(0.42 + night_level * 0.07, 0.55, wet.y);
	CLEARCOAT = ride_ground_coat(wet, 0.035, grit);
	CLEARCOAT_ROUGHNESS = ride_ground_coat_roughness(wet, footprint, grit);
}
