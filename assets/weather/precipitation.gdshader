shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never, skip_vertex_transform;

uniform bool snow;
uniform float intensity : hint_range(0.0, 1.0);
uniform float weather_time;
uniform vec3 fall_volume = vec3(23.0, 13.0, 27.0);
uniform vec3 eye_motion = vec3(0.0);

varying float particle_alpha;

void vertex() {
	vec4 seed = INSTANCE_CUSTOM;
	vec3 anchor = MODEL_MATRIX[3].xyz;
	vec3 wind = snow ? vec3(0.63, -1.28, 0.25) : vec3(2.2, -16.0, 0.84);
	wind.y *= mix(0.74, 1.25, seed.w);
	vec3 offset = (fract(seed.xyz + (wind * weather_time - anchor) / fall_volume + vec3(0.5)) - vec3(0.5)) * fall_volume;
	if (snow) {
		offset.x += sin(weather_time * 1.7 + seed.y * 21.0) * 0.35;
		offset.z += cos(weather_time * 1.3 + seed.x * 18.0) * 0.21;
	}
	vec3 particle_view = (VIEW_MATRIX * vec4(anchor + offset, 1.0)).xyz;
	vec3 motion = mat3(VIEW_MATRIX) * (wind - eye_motion);
	vec2 projected = motion.xy - motion.z * particle_view.xy / min(particle_view.z, -1.0);
	vec2 fall_axis = normalize(projected + vec2(0.0001, 0.0));
	vec2 across = vec2(-fall_axis.y, fall_axis.x);
	float width = snow ? mix(0.024, 0.079, seed.w * seed.w) : mix(0.005, 0.014, seed.w);
	float height = snow ? width * mix(0.67, 0.92, seed.z) : mix(0.20, 0.46, seed.w);
	if (!snow) {
		height *= clamp(length(projected) * .0625, .68, 1.78);
	}
	VERTEX = particle_view + vec3(across * VERTEX.x * width + fall_axis * VERTEX.y * height, 0.0);
	float frame = max(max(abs(offset.x) / fall_volume.x, abs(offset.z) / fall_volume.z), abs(offset.y) / fall_volume.y);
	float edge = 1.0 - smoothstep(0.39, 0.50, frame);
	float distance_to_view = length(particle_view);
	float depth = (snow ? smoothstep(0.70, 1.45, distance_to_view)
		: smoothstep(1.55, 3.0, distance_to_view)) * (1.0 - smoothstep(10.0, 16.0, distance_to_view));
	float appearance = seed.x * 0.8;
	float opacity = snow ? intensity : smoothstep(appearance, appearance + 0.2, intensity);
	particle_alpha = edge * depth * opacity * mix(0.47, 0.94, seed.z);
}

void fragment() {
	vec2 centered = (UV - vec2(0.5)) * 2.0;
	float flake = 1.0 - smoothstep(0.19, 0.94, length(centered));
	float shaft = (1.0 - smoothstep(0.08, 0.90, abs(centered.x))) * sin(UV.y * 3.141593);
	ALBEDO = snow ? vec3(0.89, 0.94, 1.0) : vec3(0.51, 0.60, 0.69);
	ALPHA = particle_alpha * (snow ? flake * 0.94 : shaft * 0.45);
}
