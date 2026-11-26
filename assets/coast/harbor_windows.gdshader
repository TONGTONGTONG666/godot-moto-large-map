shader_type spatial;
render_mode unshaded;

uniform vec4 glass_color : source_color = vec4(0.12, 0.17, 0.20, 1.0);
uniform vec4 light_color : source_color = vec4(1.0, 0.82, 0.65, 1.0);
uniform float lighting = 0.0;
uniform float bright_spot = 2.4;
uniform float floor_height;

varying vec3 room_at;
varying vec3 room_normal;
varying float legacy_height;

void vertex() {
	room_at = VERTEX;
	room_normal = NORMAL;
	legacy_height = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y - floor_height;
}

float lamp_pool(vec3 at, vec3 normal, vec3 lamp, float falloff) {
	vec3 offset = lamp - at;
	float distance_sq = dot(offset, offset);
	float face = max(dot(normal, offset * inversesqrt(max(distance_sq, 0.001))), 0.0);
	float below = 1.0 - smoothstep(-0.05, 0.25, -offset.y);
	return (0.12 + 0.88 * face) * below / (0.34 + distance_sq * falloff);
}

void fragment() {
	if (UV.x < 0.01) {
		float spill = exp(-abs(legacy_height - bright_spot) * 1.28);
		ALBEDO = glass_color.rgb * 0.45;
		EMISSION = light_color.rgb * lighting * (0.56 + 0.39 * spill);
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
		ALBEDO = COLOR.rgb * mix(daylight, bounce, night) * shade;
		EMISSION = COLOR.rgb * light_color.rgb * lamp * night * (upper ? 1.15 : 2.3);
	}
}
