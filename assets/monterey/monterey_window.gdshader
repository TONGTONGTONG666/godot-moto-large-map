shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://assets/coast/window_interior.gdshaderinc"

uniform float retail = 0.0;
uniform float night_level = 0.0;

varying vec3 pane_up;

void vertex() {
	pane_up = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
}

void fragment() {
	vec2 cell = floor(vec2(UV.x, -UV.y));
	vec2 opening = fract(vec2(UV.x, -UV.y));
	float seed = fract(sin(dot(cell, vec2(127.1, 311.7))) * 43758.5453);
	float lit = step(seed, mix(.45, .96, retail));
	float night = night_level * lit;
	vec3 normal = normalize(NORMAL);
	// glTF 的 V 自上而下，转回室内坐标后，吊灯在上、柜台在下。
	float facing = clamp(dot(normal, VIEW), 0.0, 1.0);
	vec2 footprint_size = fwidth(UV);
	float footprint = max(footprint_size.x, footprint_size.y);
	vec3 room = mix(vec3(.095, .082, .063), vec3(.28, .17, .070), night);
	float fixture = 0.0;
	if (footprint < .085 && facing > .12) {
		vec3 across = normalize(cross(pane_up, normal));
		vec3 up = cross(normal, across);
		vec3 ray = interior_ray(VIEW, across, up, facing);
		vec3 dimensions = mix(vec3(1.32, 1.70, 2.05), vec3(2.18, 2.08, 3.65), retail);
		vec3 detail = interior_room(opening, ray, dimensions, seed, retail, night, footprint, fixture);
		float blend = (1.0 - smoothstep(.032, .085, footprint)) * smoothstep(.12, .22, facing);
		room = mix(room, detail, blend);
		fixture *= blend;
	}
	vec3 reflected = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, normal);
	ALBEDO = interior_glass(room, vec3(.36, .43, .47), reflected, facing, night_level);
	ROUGHNESS = mix(.25, .18, retail * night_level);
	METALLIC = .08;
	SPECULAR = .42;
	float shopfront = smoothstep(.02, .32, opening.y) * (1.0 - smoothstep(.66, .95, opening.y));
	vec3 lamplight = vec3(1.0, .54, .20);
	vec3 street_glint = vec3(.90, .48, .19) * retail * night_level
		* smoothstep(.03, .55, -reflected.y) * pow(1.0 - facing, 2.0) * .18;
	EMISSION = (room * mix(.92, 1.92, retail) + lamplight * (.18 + fixture * .82 + shopfront * retail * .31))
		* night + street_glint;
}
