shader_type spatial;
render_mode cull_disabled, diffuse_burley;

#include "res://assets/weather/surface.gdshaderinc"

varying vec3 branch_at;
uniform float coast_sunlight = 1.0;
varying float skyward;
varying float height_on_tree;

void vertex() {
	branch_at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	skyward = normalize(MODEL_NORMAL_MATRIX * NORMAL).y;
	height_on_tree = VERTEX.y;
	float tip = step(0.0, UV.x) * smoothstep(0.0, 1.0, UV.y) * smoothstep(0.2, 1.7, VERTEX.y);
	VERTEX.xz += vec2(0.014, 0.007) * tip * sin(dot(branch_at.xz, vec2(0.31, 0.17)) + TIME * 1.21);
}

void fragment() {
	// The solid bark uses negative U. Each foliage spray has a stem and swept needles.
	vec3 pigment = pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2));
	float coverage = 1.0;
	float coat = 0.0;
	if (UV.x >= 0.0) {
		float side = abs(UV.x - .5) * 2.0;
		float sweep = UV.y * 18.0 - side * 3.7 + sin(UV.y * 52.0 + side * 5.0) * .16;
		float footprint = fwidth(sweep);
		float spacing = abs(fract(sweep) - .5);
		float needles = 1.0 - smoothstep(.17, .28 + min(.22, footprint * .25), spacing);
		float stem = 1.0 - smoothstep(.018, .084, side);
		float far_crown = smoothstep(.46, 1.28, footprint);
		coverage = mix(max(needles, stem), .68, far_crown);
		pigment *= mix(.83, 1.24, mix(UV.y, .42, far_crown));
		if (weather_surface_state.y > .001) {
			float drifting = ride_weather_noise(branch_at.xz * 1.3 + vec2(branch_at.y * .72));
			coat = weather_surface_state.y * smoothstep(.20, .74, height_on_tree)
				* smoothstep(.41, .92, skyward + (drifting - .37) * .87) * .78;
		}
	}
	float wet = weather_surface_state.x;
	ALPHA = coverage;
	ALPHA_SCISSOR_THRESHOLD = .42;
	ALBEDO = mix(pigment * (1.0 - wet * .21), vec3(.57, .67, .74), coat);
	ROUGHNESS = mix(.91 - wet * .24, .84, coat);
	SPECULAR = .22 + wet * .14;
	BACKLIGHT = sqrt(pigment) * vec3(.43, .48, .19) * (.15 + .85 * coast_sunlight)
		* (.25 + .75 * clamp(UV.y, 0.0, 1.0)) * (1.0 - coat) * step(0.0, UV.x);
}
