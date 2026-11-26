shader_type spatial;
render_mode cull_disabled;

varying vec3 world_at;

void vertex() {
	world_at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float current = UV.y - TIME * 0.72;
	float long_ripple = sin(current * 4.3 + sin(UV.x * 22.0 + current * 0.27) * 1.9);
	float short_ripple = sin(UV.x * 73.0 + current * 6.0) * 0.38;
	float ripple = long_ripple + short_ripple;
	float edge = smoothstep(0.24, 0.65, abs(UV.x));
	vec3 water = mix(vec3(0.031, 0.096, 0.093), vec3(0.096, 0.132, 0.112), edge);
	float below_gate = smoothstep(-39.0, -32.0, world_at.z) * (1.0 - smoothstep(-31.0, -12.0, world_at.z));
	float foam = below_gate * smoothstep(0.33, 0.98, ripple) * (1.0 - edge);
	ALBEDO = mix(water * (1.0 + ripple * 0.12), vec3(0.64, 0.75, 0.69), foam * 0.72);
	NORMAL_MAP = vec3(0.5 + short_ripple * 0.12, 0.5 + long_ripple * 0.045, 1.0);
	ROUGHNESS = 0.26 + edge * 0.20 + foam * 0.28;
	SPECULAR = 0.62;
}
