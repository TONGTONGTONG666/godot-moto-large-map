shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, shadows_disabled;

uniform float night : hint_range(0.0, 1.0) = 0.0;
varying vec3 location_world;

void vertex() {
	location_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float incidence = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float reflection = pow(1.0 - incidence, 3.5);
	float top = smoothstep(-0.42, 0.32, normalize(VIEW).y);
	float runoff = pow(0.5 + 0.5 * sin((location_world.z + location_world.x) * 87.0
		+ 0.29 * sin(location_world.y * 4.1)), 15.0);
	vec3 exterior = mix(vec3(0.08, 0.13, 0.16), vec3(0.40, 0.53, 0.61), top);
	vec3 rain_glass = vec3(0.032, 0.054, 0.077) + vec3(0.07, 0.11, 0.18) * top;
	ALBEDO = mix(exterior, rain_glass, night);
	ALPHA = 0.026 + reflection * mix(0.285, 0.21, night) + runoff * 0.025 * reflection;
}
