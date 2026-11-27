shader_type spatial;
render_mode blend_mix, depth_draw_never, shadows_disabled;

void fragment() {
	float grazing = 1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	// 镀膜只在斜角反光，中心刻度与夜间发光字符保持清晰。
	vec3 reflection = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
	float sky = smoothstep(-.16, .67, reflection.y);
	float diagonal = smoothstep(.22, .84, abs(reflection.x * .68 + reflection.y * .74));
	float coat = grazing * grazing * grazing;
	ALBEDO = mix(vec3(.12, .18, .21), vec3(.18, .30, .36), sky);
	METALLIC = 0.0;
	ROUGHNESS = .18;
	CLEARCOAT = .52;
	CLEARCOAT_ROUGHNESS = .17;
	SPECULAR = .38;
	EMISSION = vec3(.041, .085, .109) * sky * diagonal * coat;
	ALPHA = .018 + coat * (.085 + .068 * sky * diagonal);
}
