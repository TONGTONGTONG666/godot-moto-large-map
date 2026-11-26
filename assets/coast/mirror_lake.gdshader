shader_type spatial;
render_mode cull_disabled;

varying vec3 world_at;

void vertex() {
	world_at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_at.xz;
	float gust = sin(dot(p, vec2(0.041, 0.083)) + TIME * 0.29);
	float a = sin(dot(p, vec2(0.76, 0.41)) - TIME * 1.38 + gust * 1.17);
	float b = sin(dot(p, vec2(-0.33, 1.45)) + TIME * 1.12 - gust * 0.85);
	float chop = sin(dot(p, vec2(2.83, -1.07)) - TIME * 1.98 + a * 0.71);
	float r = length((p - vec2(3160.0, -48.0)) / vec2(437.0, 220.0));
	if (r > 1.04) {
		discard;
	}
	float shoal = smoothstep(0.73, 1.0, r);
	ALBEDO = mix(vec3(0.022, 0.088, 0.12), vec3(0.085, 0.17, 0.16), shoal) * (1.0 + 0.066 * gust);
	NORMAL_MAP = vec3(0.5 + a * 0.039 + chop * 0.018, 0.5 + b * 0.054 + chop * 0.014, 1.0);
	ROUGHNESS = 0.23 + shoal * 0.12;
	SPECULAR = 0.54;
}
