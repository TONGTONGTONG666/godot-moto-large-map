shader_type spatial;
render_mode cull_back;

uniform bool lcd = false;
uniform vec4 ink : source_color = vec4(0.74, 0.85, 0.9, 1.0);
uniform float rpm_ratio : hint_range(0.0, 1.0);

void fragment() {
	vec2 rounded = max(abs(UV - 0.5) - vec2(0.47, 0.43), 0.0);
	if (length(rounded * vec2(2.0, 1.0)) > 0.071) {
		discard;
	}
	float progress = (UV.x - 0.064) / 0.872;
	float bar = step(0.151, UV.y) * (1.0 - step(0.243, UV.y))
		* step(0.0, progress) * (1.0 - step(1.0, progress));
	float segments = smoothstep(0.115, 0.205, fract(progress * 20.0));
	// 红区保留低亮度刻度，点亮时用暖红区分转速段。
	float red_zone = step(.865, progress);
	float fill = mix(.052, .145, red_zone) + .54 * (1.0 - smoothstep(rpm_ratio, rpm_ratio + .022, progress));
	vec3 tach_color = mix(ink.rgb, vec3(1.0, .24, .09), red_zone);
	float dividing = step(0.055, UV.x) * (1.0 - step(0.945, UV.x))
		* (1.0 - smoothstep(0.003, 0.011, abs(UV.y - 0.72)));
	float gear_well = step(0.738, UV.x) * (1.0 - step(0.94, UV.x)) * step(0.30, UV.y)
		* (1.0 - step(0.697, UV.y));
	float edge = smoothstep(0.446, 0.498, max(abs(UV.x - 0.5), abs(UV.y - 0.5)));
	float flare = pow(1.0 - abs(dot(normalize(NORMAL), normalize(VIEW))), 3.0);
	vec3 glass = lcd ? vec3(0.025, 0.037, 0.029) : vec3(0.010, 0.017, 0.022);
	ALBEDO = glass + vec3(0.010, 0.017, 0.024) * (flare + edge * 0.5);
	ROUGHNESS = 0.34;
	SPECULAR = 0.31;
	CLEARCOAT = 0.26;
	CLEARCOAT_ROUGHNESS = 0.22;
	EMISSION = tach_color * fill * segments * bar
		+ ink.rgb * (0.012 + dividing * 0.07 + gear_well * 0.025);
}
