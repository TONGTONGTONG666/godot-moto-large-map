shader_type spatial;

uniform float port_height = 0.6;
varying float heat_distance;

void vertex() {
	heat_distance = port_height - VERTEX.y;
}

void fragment() {
	vec3 straw = vec3(0.30, 0.24, 0.16);
	vec3 oxide = vec3(0.15, 0.16, 0.21);
	vec3 steel = vec3(0.31, 0.32, 0.31);
	ALBEDO = mix(mix(straw, oxide, smoothstep(0.009, 0.070, heat_distance)),
		steel, smoothstep(0.075, 0.19, heat_distance));
	METALLIC = 0.82;
	ROUGHNESS = 0.34;
}
