shader_type spatial;
render_mode blend_mix, depth_draw_never, shadows_disabled;

void fragment() {
	float grazing = 1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	ALBEDO = vec3(0.27, 0.34, 0.36);
	METALLIC = 0.0;
	ROUGHNESS = 0.13;
	CLEARCOAT = 0.68;
	CLEARCOAT_ROUGHNESS = 0.11;
	SPECULAR = 0.48;
	ALPHA = 0.028 + 0.23 * pow(grazing, 3.0);
}
