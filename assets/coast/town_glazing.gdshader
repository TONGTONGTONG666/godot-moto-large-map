shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D glazing_texture : source_color, hint_default_white, filter_linear_mipmap_anisotropic;
uniform bool storefront = false;
uniform float evening : hint_range(0.0, 1.0) = 0.0;

varying vec3 pane_local;
varying vec3 pane_normal;
varying vec2 facade_seed;

float pane_hash(vec2 cell) {
	vec3 p = fract(cell.xyx * vec3(.1031, .1277, .1193));
	p += dot(p, p.yzx + 19.19);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	// The source mesh origin is at one corner of its repeated facade.
	pane_local = VERTEX + vec3(-1.5, 0.0, 5.0);
	pane_normal = NORMAL;
	facade_seed = floor(MODEL_MATRIX[3].xz);
}

void fragment() {
	float side_wall = step(.5, abs(pane_normal.x));
	float along = mix(pane_local.x, pane_local.z, side_wall);
	vec2 facade = vec2(along + 4.5, pane_local.y) / 3.0;
	float seed = pane_hash(floor(facade) + facade_seed * .072 + pane_normal.xz * 17.0);
	float opaque = step(.36, seed);
	if (storefront) {
		opaque = .79;
	}
	vec2 pane = fract(facade);
	float front = clamp(dot(normalize(VIEW), NORMAL), 0.0, 1.0);
	float reflected_y = (mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL)).y;
	float sky = smoothstep(-.4, .53, reflected_y) * (.32 + .68 * pow(1.0 - front, 2.0));
	vec3 grain = texture(glazing_texture, UV).rgb;
	float mottling = clamp(dot(grain, vec3(.21, .72, .07)), 0.0, 1.0);
	vec3 window_tint = vec3(.028, .039, .043) * (.85 + mottling * .39 + .18 * seed);
	ALBEDO = window_tint + vec3(.043, .061, .071) * sky;
	ROUGHNESS = mix(.34, .44, mottling);
	METALLIC = .13;
	SPECULAR = .36;

	float shadow = smoothstep(.21, .73, pane.y);
	float edge = smoothstep(.09, .4, pane.x) * (1.0 - smoothstep(.60, .91, pane.x));
	float rows = pane.y * 17.0 + seed * 2.0;
	float slat = smoothstep(.17, .47, abs(fract(rows) - .5));
	float blind = mix(.23, slat, 1.0 - smoothstep(.23, .69, fwidth(rows)));
	vec3 interior = mix(vec3(.66, .36, .16), vec3(.76, .54, .32), seed) *
		(.24 + .31 * shadow + .24 * edge + .11 * blind);
	EMISSION = interior * opaque * evening * (.8 - .27 * sky);
}
