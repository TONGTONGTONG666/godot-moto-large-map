shader_type spatial;
render_mode unshaded, shadows_disabled;

uniform float opacity = 1.0;

void fragment() {
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.0);
	ALBEDO = mix(vec3(0.03, 0.54, 0.57), vec3(0.56, 1.0, 0.95), rim);
	ALPHA = (0.34 + rim * 0.43) * opacity;
	ALPHA_HASH_SCALE = 1.0;
}
