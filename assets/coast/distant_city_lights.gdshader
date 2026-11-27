shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform float night_level : hint_range(0.0, 1.0) = 0.0;
varying flat vec3 lamp_color;
varying flat float lamp_energy;

void vertex() {
	vec3 center = MODELVIEW_MATRIX[3].xyz;
	float distance_to_eye = length(center);
	float kind = INSTANCE_CUSTOM.x;
	float phase = INSTANCE_CUSTOM.y;
	float size = INSTANCE_CUSTOM.z;
	float pulse = 0.94 + 0.06 * sin(TIME * 1.55 + phase * 6.2831853);
	lamp_color = vec3(1.0, 0.60, 0.24);
	if (kind > 0.83) {
		lamp_color = vec3(0.25, 0.93, 0.86);
	} else if (kind > 0.50) {
		lamp_color = vec3(1.0, 0.073, 0.036);
		float flash = fract(TIME / 1.7 + phase);
		pulse = smoothstep(0.0, 0.022, flash) * (1.0 - smoothstep(0.12, 0.17, flash));
	} else if (kind > 0.17) {
		lamp_color = vec3(0.78, 0.89, 1.0);
	}
	float range_fade = smoothstep(12.0, 45.0, distance_to_eye)
		* (1.0 - smoothstep(2160.0, 2500.0, distance_to_eye));
	lamp_energy = night_level * pulse * range_fade * INSTANCE_CUSTOM.w;
	// 灯芯随距离放大以保持远眺可辨性，面片仍接受地形和建筑的深度遮挡。
	float diameter = size * (0.36 + distance_to_eye * 0.0066);
	MODELVIEW_MATRIX = mat4(1.0);
	VERTEX = center + vec3(VERTEX.xy * diameter * step(0.0001, lamp_energy), 0.0);
}

void fragment() {
	vec2 offset = UV * 2.0 - 1.0;
	float radius_squared = dot(offset, offset);
	float halo = exp(-3.8 * radius_squared) * (1.0 - smoothstep(0.50, 1.0, radius_squared));
	float core = exp(-28.0 * radius_squared);
	ALBEDO = lamp_color * (0.85 + 5.2 * core);
	ALPHA = (halo * 0.54 + core * 0.62) * lamp_energy;
}
