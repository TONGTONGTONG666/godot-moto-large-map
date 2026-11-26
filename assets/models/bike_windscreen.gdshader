shader_type spatial;
render_mode cull_disabled, depth_draw_never;
uniform float tint_alpha = .079;

void fragment() {
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float fresnel = pow(1.0 - facing, 3.4);
	ALBEDO = vec3(0.22, 0.29, 0.32);
	METALLIC = 0.0;
	SPECULAR = 0.30;
	ROUGHNESS = mix(0.24, 0.34, fresnel);
	CLEARCOAT = 0.28;
	CLEARCOAT_ROUGHNESS = 0.21;
	ALPHA = tint_alpha + fresnel * 0.24;
}
