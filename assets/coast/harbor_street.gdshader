shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://assets/weather/surface.gdshaderinc"

uniform sampler2D masonry : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform int finish = 0; // mineral, painted timber, slate, glass, bare wood, rubble, plaster
uniform float evening : hint_range(0.0, 1.0);
varying vec3 at;
varying vec3 side;
varying vec3 local_point;
varying vec3 local_normal;
varying vec3 anchor;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	side = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	local_point = VERTEX;
	local_normal = NORMAL;
	anchor = MODEL_MATRIX[3].xyz;
}

void fragment() {
	vec3 color = COLOR.rgb;
	float roughness = 0.88;
	if (finish == 3) {
		float seam_x = step(abs(local_normal.x), abs(local_normal.z));
		vec2 pane = vec2(mix(local_point.z, local_point.x, seam_x), local_point.y) + 0.5;
		float tilt = pow(1.0 - max(dot(normalize(NORMAL), normalize(VIEW)), 0.0), 2.0);
		float curtain = smoothstep(0.22, 0.55, pane.y + 0.22 * sin(pane.x * 7.0));
		float selection = ride_weather_hash(floor(anchor.xz * 8.0) + round(anchor.y * 6.0));
		vec3 patina = mix(vec3(dot(color, vec3(0.23, 0.65, 0.12))), color, 0.60);
		ALBEDO = patina * mix(0.37, 0.72, curtain) + vec3(0.017, 0.023, 0.032) * tilt;
		METALLIC = 0.06;
		ROUGHNESS = 0.25 + selection * 0.11;
		EMISSION = vec3(1.25, 0.73, 0.32) * evening * smoothstep(0.49, 0.77, selection)
			* mix(0.36, 0.84, curtain) * (1.0 - tilt * 0.35);
		if (COLOR.a < 0.75) {
			EMISSION = vec3(1.65, 0.81, 0.30) * evening * mix(0.67, 0.96, curtain);
		}
	} else {
		vec3 weights = pow(abs(side), vec3(5.0));
		weights /= max(dot(weights, vec3(1.0)), 0.001);
		float chip = texture(masonry, at.zy * 0.72).r * weights.x
			+ texture(masonry, at.xz * 0.72).r * weights.y
			+ texture(masonry, at.xy * 0.72).r * weights.z;
		vec2 grain = vec2(mix(at.z, at.x, step(abs(side.x), abs(side.z))), at.y);
		if (finish == 1 || finish == 4) {
			float seam = fract((at.y - anchor.y * 0.014) / 0.191);
			float sharp = max(fwidth(at.y / 0.191), 0.012);
			float course = smoothstep(0.012, 0.06 + sharp, seam);
			float join = (1.0 - course) * (1.0 - smoothstep(0.33, 0.9, sharp)) * (1.0 - abs(side.y));
			float fiber = ride_weather_noise(grain * vec2(2.3, 69.0));
			color *= mix(0.75, 1.10, chip * 0.44 + fiber * 0.56) * (1.0 - join * (finish == 1 ? 0.32 : 0.08));
			roughness = 0.82 - fiber * 0.14;
		} else if (finish == 2) {
			float course_coordinate = local_point.z * 19.0;
			float course = fract(course_coordinate);
			float join = (1.0 - smoothstep(0.029, 0.066 + fwidth(course_coordinate), course))
				* (1.0 - smoothstep(0.35, 0.85, fwidth(course_coordinate)));
			float oxidized = ride_weather_noise(at.xz * 0.57);
			color *= (0.77 + chip * 0.51 + oxidized * 0.22) * (1.0 - join * 0.14);
			roughness = 0.78;
		} else {
			float stain = ride_weather_noise(grain * (finish == 6 ? vec2(3.8, 0.64) : vec2(1.6, 1.9)));
			float weathering = smoothstep(0.37, 0.82, stain);
			if (finish == 5) {
				float lichen = weathering * smoothstep(0.35, 0.68, chip);
				color *= (0.49 + chip * 0.98) * mix(vec3(1.0), vec3(0.74, 0.82, 0.60), lichen * 0.57);
			} else if (finish == 6) {
				float footing = smoothstep(.06, 1.19, max(0.0, at.y - anchor.y));
				float wash = ride_weather_noise(grain * vec2(.31, .55));
				float rain_stain = weathering * (1.0 - footing * .72);
				color *= (.79 + chip * .37 + wash * .12) * (1.0 - rain_stain * .25);
			} else {
				color *= (0.68 + chip * 0.62) * (1.0 - weathering * 0.22);
			}
			if (finish >= 5) {
				float relief = chip * (finish == 5 ? .018 : .008);
				vec3 across = cross(dFdy(VERTEX), NORMAL);
				vec3 along = cross(NORMAL, dFdx(VERTEX));
				float area = dot(dFdx(VERTEX), across);
				if (abs(area) > 0.00000001) {
					NORMAL = normalize(NORMAL - (dFdx(relief) * across + dFdy(relief) * along) / area);
				}
			}
			roughness = 0.78 + chip * 0.18;
		}
		apply_ride_weather(at, max(side.y, 0.0), 0.08, color, roughness);
		ALBEDO = color;
		ROUGHNESS = roughness;
	}
}
