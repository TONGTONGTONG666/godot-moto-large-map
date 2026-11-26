shader_type spatial;
render_mode cull_disabled, depth_draw_never, specular_disabled;

uniform float run_length = 175.0;

float hash(vec2 at) {
	return fract(sin(dot(at, vec2(127.1, 311.7))) * 43758.5453);
}

float value_noise(vec2 at) {
	vec2 cell = floor(at);
	vec2 f = fract(at);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(cell), hash(cell + vec2(1, 0)), f.x),
		mix(hash(cell + vec2(0, 1)), hash(cell + vec2(1)), f.x), f.y);
}

void fragment() {
	float edge = UV.y;
	float churn = value_noise(vec2(UV.x * .39, edge * 9.0) - vec2(TIME * .16, 0));
	float fringe = sin(UV.x * .22 + TIME * .7) * .10 + churn * .14;
	float wash = smoothstep(.04, .21, edge) * (1.0 - smoothstep(.27, .57, edge + fringe));
	float breaker = 1.0 - smoothstep(.026, .11, abs(edge - .70 + fringe
		+ sin(TIME * 1.9 + UV.x * .107) * .10));
	float lace = smoothstep(.38, .67, churn * .66
		+ value_noise(vec2(UV.x * 1.71, edge * 35.0)) * .43);
	float pockets = smoothstep(.24, .63, value_noise(vec2(UV.x * .14, edge * 4.0)));
	ALBEDO = mix(vec3(.46, .63, .65), vec3(.86, .91, .89), lace);
	ROUGHNESS = .73;
	float surge = sin(TIME*.88 + UV.x*.103 + pockets*2.2);
	float inner = 1.-smoothstep(.022,.095,abs(edge-.40+fringe*.63-surge*.095));
	float froth = max(breaker*.84,inner*.68) + wash*(.42+.18*surge);
	ALPHA = min(.91,froth)*mix(.18,1.,lace)*mix(.22,1.,pockets)
		* smoothstep(0.0, 13.0, UV.x) * (1.0 - smoothstep(run_length - 28.0, run_length, UV.x));
}
