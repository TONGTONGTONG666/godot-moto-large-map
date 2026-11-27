shader_type spatial;
render_mode unshaded, blend_add, cull_back, depth_draw_never, shadows_disabled, fog_disabled;

uniform float night_level = 0.0;
uniform vec2 weather_surface_state = vec2(0.0);
varying float depth_on_axis;
varying float distance_fade;

void vertex() {
	depth_on_axis = clamp(0.5 - VERTEX.y, 0.0, 1.0);
	distance_fade = 1.0 - smoothstep(100.0, 150.0, distance(MODEL_MATRIX[3].xyz, CAMERA_POSITION_WORLD));
	VERTEX *= distance_fade > 0.0 ? 1.0 : 0.0;
}

void fragment() {
	float face = max(dot(normalize(NORMAL), VIEW), 0.0);
	float feather = smoothstep(0.02, 0.80, face);
	float falloff = smoothstep(0.0, 0.045, depth_on_axis) * pow(1.0 - depth_on_axis, 1.35);
	ALBEDO = vec3(1.0, 0.67, 0.34);
	ALPHA = feather * falloff * distance_fade * night_level * (0.082 + 0.047 * weather_surface_state.x);
}
