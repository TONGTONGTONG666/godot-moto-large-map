shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://assets/coast/window_interior.gdshaderinc"

uniform float evening : hint_range(0.0, 1.0) = 0.0;

varying vec3 pane_point;
varying vec3 pane_normal;
varying vec3 window_origin;
varying vec2 pane_size;
varying vec3 pane_across;
varying vec3 pane_up;

void vertex() {
	pane_point = VERTEX + .5;
	pane_normal = NORMAL;
	window_origin = MODEL_MATRIX[3].xyz;
	pane_size = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	pane_across = normalize(MODELVIEW_MATRIX[0].xyz);
	pane_up = normalize(MODELVIEW_MATRIX[1].xyz);
}

void fragment() {
	vec2 uv = pane_point.xy;
	vec2 pixel = fwidth(uv);
	float footprint = max(pixel.x, pixel.y);
	vec2 edge = min(uv, 1.0 - uv);
	vec2 trim = 1.0 - smoothstep(vec2(.012), vec2(.022) + pixel * .45, edge);
	float frame = max(max(trim.x, trim.y), 1.0 - step(.5, abs(pane_normal.z)));
	float facing = clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
	float seed = fract(dot(floor(window_origin.xz * 3.0), vec2(.3721, .6157)) + window_origin.y * .4321);
	float night = evening * (.35 + .65 * smoothstep(.12, .72, seed));
	vec3 room = COLOR.rgb * .49;
	float fixture = 0.0;
	if (footprint < .18 && frame < .99) {
		vec3 ray = interior_ray(VIEW, pane_across, pane_up, facing);
		vec3 near_room = interior_room((uv - .018) / .964, ray, vec3(pane_size * .964, 3.35),
			seed, 1.0, night, footprint, fixture);
		float detail = 1.0 - smoothstep(.09, .18, footprint);
		room = mix(room, near_room, detail);
		fixture *= detail;
	}
	vec3 reflected = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
	ALBEDO = mix(interior_glass(room, COLOR.rgb, reflected, facing, evening),
		COLOR.rgb * .58 + vec3(.027, .022, .015), frame);
	ROUGHNESS = mix(.19 + seed * .065, .35, frame);
	METALLIC = mix(.08, .58, frame);
	SPECULAR = .55;
	EMISSION = (room * .86 + vec3(.88, .43, .13) * (fixture + .29)) * night * (1.0 - frame);
}
