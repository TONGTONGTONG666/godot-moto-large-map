shader_type spatial;
render_mode cull_disabled, specular_disabled;
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = .65;
}
void light() {
	float incidence = abs(dot(NORMAL,LIGHT));
	float alignment = max(dot(LIGHT,VIEW),0.);
	float beads = LIGHT_IS_DIRECTIONAL ? 0. : 3.8*pow(alignment,26.)*smoothstep(.02,.35,incidence);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * (incidence + beads) / PI;
}
