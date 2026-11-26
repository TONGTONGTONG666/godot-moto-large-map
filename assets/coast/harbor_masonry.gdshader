shader_type spatial;

#include "res://assets/weather/surface.gdshaderinc"

uniform sampler2D stone : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec4 plaster : source_color = vec4(0.78, 0.72, 0.61, 1.0);
uniform float texture_scale = 0.69;
uniform float grain_strength = 0.55;
uniform float snow_exposure = 0.0;

varying vec3 at;
varying vec3 side;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	side = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 weights = pow(abs(side), vec3(4.0));
	weights /= max(dot(weights, vec3(1.0)), 0.001);
	float grain = texture(stone, at.zy * texture_scale).r * weights.x
		+ texture(stone, at.xz * texture_scale).r * weights.y
		+ texture(stone, at.xy * texture_scale).r * weights.z;
	float runoff = ride_weather_noise(vec2(at.x + at.z * 1.09, at.y * 0.14) * 3.0);
	float damp = smoothstep(0.52, 0.88, runoff) * (1.0 - smoothstep(0.16, 2.14, fract(at.y * 0.18) * 5.55));
	vec3 color = plaster.rgb * mix(1.0, 0.66 + grain * 0.73, grain_strength) * (1.0 - damp * 0.24);
	float roughness = 0.88 - grain * 0.13;
	apply_ride_weather(at, max(side.y, 0.0) * snow_exposure, 0.16, color, roughness);
	ALBEDO = color;
	ROUGHNESS = roughness;
}
