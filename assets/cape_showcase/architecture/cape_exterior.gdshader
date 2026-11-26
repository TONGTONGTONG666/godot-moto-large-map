shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://assets/weather/surface.gdshaderinc"

uniform sampler2D patina : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D relief : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform float normal_strength = .65;
uniform float dry_roughness = .82;
varying vec3 at_world;
varying vec3 up_world;

void vertex() {
	at_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	up_world = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	float facing = max(0.0, normalize(up_world).y);
	float wet = weather_surface_state.x;
	float snow = weather_surface_state.y;
	float grain = ride_weather_noise(at_world.xz * 3.5 + vec2(at_world.y * 1.9, 0.0));
	vec3 pigment = texture(patina, UV).rgb * COLOR.rgb;
	float soak = wet * (.21 + facing * .51 + grain * .22);
	float cap = snow * smoothstep(.48, .87, facing + (grain - .5) * .20);
	ALBEDO = mix(pigment * (1.0 - soak * .21),
		vec3(.73, .80, .86) * (.82 + grain * .17), cap);
	NORMAL_MAP = texture(relief, UV).rgb;
	NORMAL_MAP_DEPTH = normal_strength * (1.0 - cap * .76);
	ROUGHNESS = mix(mix(dry_roughness, .48, soak * .63), .89, cap);
}
