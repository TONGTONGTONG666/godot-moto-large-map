shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, fog_disabled;

uniform float night_strength : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 offset = vec2((abs(UV.x - 0.5) - 0.25) * 5.0, (UV.y - 0.5) * 2.0);
	float falloff = max(1.0 - dot(offset, offset), 0.0);
	float facing = smoothstep(0.12, 0.86, dot(NORMAL, VIEW));
	float distance_fade = 1.0 - smoothstep(38.0, 55.0, length(VERTEX));
	ALBEDO = vec3(1.0, 0.85, 0.66);
	ALPHA = 0.18 * night_strength * falloff * falloff * facing * distance_fade;
}
