shader_type fog;

uniform float weather_density = 0.0;
uniform vec3 mist_tint : source_color = vec3(0.59, 0.65, 0.67);

void fog() {
	// A shallow bank with an irregular upper edge. The volume is anchored
	// to the terrain so it stays in the valley as the rider passes it.
	vec3 p = UVW * 2.0 - 1.0;
	float bank = 0.78 + 0.12 * sin(p.x * 6.2 + p.z * 2.35 + TIME * 0.021)
		+ 0.08 * cos(p.x * 9.1 - p.z * 6.3 - TIME * 0.017);
	float edge = 1.0 - smoothstep(0.19, bank, length(p.xz));
	float height = 1.0 - smoothstep(0.04, 0.92, abs(p.y) + 0.14 * p.x);
	float wisp = 0.73 + 0.16 * sin(p.z * 5.0 + p.x * 3.0 + p.y * 4.6);
	DENSITY = weather_density * edge * height * wisp;
	ALBEDO = mist_tint;
}
