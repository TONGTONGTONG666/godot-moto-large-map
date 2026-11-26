shader_type spatial;

uniform vec4 brine : source_color = vec4(0.30, 0.53, 0.48, 1.0);
uniform vec2 pond_size = vec2(40.0, 32.0);

void fragment() {
	vec2 p = UV * pond_size;
	vec2 border = min(UV, 1.0 - UV) * pond_size;
	float edge = min(border.x, border.y);
	float wind = sin(p.x * 0.31 - p.y * 0.62 + TIME * 0.46);
	float current = sin(p.x * 0.82 + p.y * 0.51 + TIME * 0.67 + 1.5 * wind);
	float chop = sin(p.x * 1.54 - p.y * 2.42 + TIME * 1.25)
		* sin(p.x * 2.68 + p.y * 1.35 - TIME * 1.49);
	float ragged_edge = edge + sin(p.x * 2.7 + sin(p.y * 1.9)) * 0.24 + chop * 0.15;
	float shoal = 1.0 - smoothstep(1.3, 4.3, ragged_edge);
	float salt = 1.0 - smoothstep(1.65, 2.4, ragged_edge);
	vec3 water = brine.rgb * (0.83 + 0.05 * current + 0.11 * wind + 0.03 * chop);
	ALBEDO = mix(mix(water, brine.rgb * 1.7, shoal * 0.59), vec3(0.48, 0.42, 0.32), salt * 0.82);
	NORMAL_MAP = vec3(0.5 + current * 0.022 + chop * 0.012, 0.5 + wind * 0.029, 1.0);
	ROUGHNESS = 0.28 + shoal * 0.24;
	SPECULAR = 0.51;
}
