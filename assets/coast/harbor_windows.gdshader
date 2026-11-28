shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://assets/coast/window_interior.gdshaderinc"

uniform vec4 glass_color : source_color = vec4(0.12, 0.17, 0.20, 1.0);
uniform vec4 light_color : source_color = vec4(1.0, 0.82, 0.65, 1.0);
uniform float lighting = 0.0;
uniform float bright_spot = 2.4;
uniform float floor_height;
uniform bool projected_panes = false;
uniform float evening : hint_range(0.0, 1.0) = 0.0;

varying vec3 room_at;
varying vec3 room_normal;
varying float legacy_height;
varying vec2 pane_size;
varying vec3 pane_across;
varying vec3 pane_up;
varying vec3 window_origin;

void vertex() {
	room_at = VERTEX;
	room_normal = NORMAL;
	legacy_height = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y - floor_height;
	if (projected_panes) {
		pane_size = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
		pane_across = normalize(MODELVIEW_MATRIX[0].xyz);
		pane_up = normalize(MODELVIEW_MATRIX[1].xyz);
		window_origin = MODEL_MATRIX[3].xyz;
	}
}

float lamp_pool(vec3 at, vec3 normal, vec3 lamp, float falloff) {
	vec3 offset = lamp - at;
	float distance_sq = dot(offset, offset);
	float face = max(dot(normal, offset * inversesqrt(max(distance_sq, 0.001))), 0.0);
	float below = 1.0 - smoothstep(-0.05, 0.25, -offset.y);
	return (0.12 + 0.88 * face) * below / (0.34 + distance_sq * falloff);
}

void fragment() {
	if (projected_panes) {
		vec2 span = vec2(max(1.0, round(pane_size.x / .99)), 1.0);
		vec2 grid = (room_at.xy + .5) * span;
		vec2 pixel = fwidth(grid);
		float footprint = max(pixel.x, pixel.y);
		vec2 pane = fract(grid);
		vec2 edge = min(pane, 1.0 - pane);
		vec2 trim = 1.0 - smoothstep(vec2(.028), vec2(.045) + pixel * .48, edge);
		float frame = max(max(trim.x, trim.y), 1.0 - step(.5, abs(room_normal.z)));
		float facing = clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
		float seed = fract(dot(floor(window_origin.xz * 5.0) + vec2(floor(grid.x), window_origin.y),
			vec2(.2937, .7139)));
		float night = evening * smoothstep(.39, .81, seed);
		vec3 room = COLOR.rgb * .54;
		float fixture = 0.0;
		if (footprint < .18 && frame < .99) {
			vec3 ray = interior_ray(VIEW, pane_across, pane_up, facing);
			vec3 near_room = interior_room((pane - .035) / .93, ray,
				vec3(pane_size / span * .93, 1.85), seed, 0.0, night, footprint, fixture);
			float detail = 1.0 - smoothstep(.09, .18, footprint);
			room = mix(room, near_room, detail);
			fixture *= detail;
		}
		vec3 reflected = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
		ALBEDO = mix(interior_glass(room, COLOR.rgb, reflected, facing, evening),
			COLOR.rgb * .44 + vec3(.067, .057, .046), frame);
		ROUGHNESS = mix(.23, .39, frame);
		METALLIC = mix(.09, .59, frame);
		SPECULAR = .54;
		EMISSION = (room * .82 + vec3(.66, .315, .098) * (fixture + .24)) * night * (1.0 - frame);
	} else if (UV.x < 0.01) {
		float spill = exp(-abs(legacy_height - bright_spot) * 1.28);
		ALBEDO = vec3(0.0);
		SPECULAR = 0.0;
		EMISSION = glass_color.rgb * 0.45 + light_color.rgb * lighting * (0.56 + 0.39 * spill);
	} else {
		vec3 normal = normalize(room_normal);
		bool upper = bright_spot > 4.0;
		float open_face = max(dot(normal, vec3(0.85, 0.45, 0.0)), 0.0);
		float window_fill = smoothstep(0.0, 3.8, room_at.x);
		float sky = (0.12 + 0.64 * open_face) * (0.44 + 0.56 * window_fill);
		vec3 daylight = vec3(0.12, 0.14, 0.17) + sky * vec3(0.68, 0.78, 0.88);
		float night = clamp(lighting / (upper ? 0.27 : 0.46), 0.0, 1.0);
		float lamplight;
		if (upper) {
			lamplight = 0.64 * lamp_pool(room_at, normal, vec3(2.14, 4.93, 2.52), 1.50)
				+ 0.28 * lamp_pool(room_at, normal, vec3(2.17, 4.94, -0.31), 2.27);
		} else {
			lamplight = 1.60 * lamp_pool(room_at, normal, vec3(2.48, 2.63, 5.57), 1.04)
				+ 0.82 * lamp_pool(room_at, normal, vec3(1.92, 2.73, 3.91), 1.22)
				+ 1.12 * lamp_pool(room_at, normal, vec3(2.39, 2.55, 2.17), 1.25)
				+ 1.13 * lamp_pool(room_at, normal, vec3(2.16, 2.64, -2.64), 1.29)
				+ 1.43 * lamp_pool(room_at, normal, vec3(2.40, 2.59, -5.04), 1.13);
			float shelf = smoothstep(0.9, 2.0, -room_at.z) * (1.0 - smoothstep(5.9, 6.9, -room_at.z))
				* (1.0 - smoothstep(0.05, 2.55, room_at.x));
			lamplight += 0.58 * shelf * max(normal.x, 0.0);
		}
		float lamp = clamp((UV.y - 0.05) / 0.88, 0.0, 1.0);
		float access = clamp((UV.x - 0.08) / 0.80, 0.0, 1.0);
		float shade = mix(0.47, 1.0, access);
		vec3 bounce = vec3(0.084, 0.073, 0.063) + light_color.rgb * lamplight;
		ALBEDO = vec3(0.0);
		SPECULAR = 0.0;
		EMISSION = COLOR.rgb * (mix(daylight, bounce, night) * shade
			+ light_color.rgb * lamp * night * (upper ? 1.15 : 2.3));
	}
}
