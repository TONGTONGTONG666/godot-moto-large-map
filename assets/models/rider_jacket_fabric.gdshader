shader_type spatial;

uniform vec4 cloth_color : source_color = vec4(.22, .20, .19, 1.0);
uniform bool sleeve = false;
uniform bool guard_panel = false;

void fragment() {
	vec2 yarn = vec2(UV.x + .32 * UV.y, UV.y - .22 * UV.x) * vec2(76.0, 91.0);
	vec2 visibility = 1.0 - smoothstep(vec2(.18), vec2(.52), fwidth(yarn));
	vec2 thread = sin(TAU * yarn) * visibility;
	float twill = dot(thread, vec2(.62, .38));
	float crease = 0.0;
	float stitch = 0.0;
	if (sleeve && !guard_panel) {
		float height = (1.0 - UV.y) * .12 - .063;
		float elbow = 1.0 - smoothstep(.014, .090, abs(height - .25));
		float wrist = 1.0 - smoothstep(.010, .061, abs(height - .429));
		float angle = PI * UV.x;
		float fold = sin(height * 182.0 + 2.4 * cos(angle) + .7 * sin(height * 59.0 + angle));
		crease = (elbow + wrist * .78) * (.34 + .66 * pow(.5 - .5 * cos(angle), 2.0)) * fold;
		float panel_edge = abs(abs(UV.x - 1.0) - .3333);
		float line = abs(panel_edge - .018);
		float dash = .5 + .5 * cos(UV.y * TAU * 27.0);
		stitch = (1.0 - smoothstep(.002, .007 + fwidth(UV.x), line))
			* smoothstep(.09, .45, dash) * (1.0 - smoothstep(.009, .035, fwidth(UV.x)));
	}
	float yarn_gain = guard_panel ? .42 : 1.0;
	float relief = .00010 * yarn_gain * twill + .0015 * crease + .00065 * stitch;
	vec3 across = cross(dFdy(VERTEX), NORMAL);
	vec3 along = cross(NORMAL, dFdx(VERTEX));
	float area = dot(dFdx(VERTEX), across);
	if (abs(area) > 1e-12) {
		NORMAL = normalize(NORMAL - (across * dFdx(relief) + along * dFdy(relief)) / area);
	}
	ALBEDO = cloth_color.rgb * (1.0 + .19 * yarn_gain * twill + .12 * crease + .48 * stitch);
	ROUGHNESS = clamp((guard_panel ? .74 : .88) - .08 * twill - .06 * crease, .65, .96);
	SPECULAR = guard_panel ? .32 : .22;
	RIM = guard_panel ? .075 : .22;
	RIM_TINT = .80;
}
