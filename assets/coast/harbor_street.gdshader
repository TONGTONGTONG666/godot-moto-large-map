shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://assets/weather/surface.gdshaderinc"

uniform sampler2D masonry : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform int finish = 0; // 矿石、涂漆木板、板岩、玻璃、裸木、毛石、灰泥。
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
		// 斜视映出天空与地平线，正视时保留退入窗框的百叶。
		float grazing = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		float fresnel = .18 + .60 * grazing * grazing;
		float sky = smoothstep(-.23, .58, (mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL)).y);
		float selection = ride_weather_hash(floor(anchor.xz * 8.0) + round(anchor.y * 6.0));
		float sunshade = smoothstep(.46 + selection * .25, .50 + selection * .25, pane.y);
		float slats = (1.0 - abs(fract(pane.y * 10.0) * 2.0 - 1.0))
			* (1.0 - smoothstep(.015, .06, fwidth(pane.y)));
		vec2 edge = min(pane, 1.0 - pane);
		float reveal = mix(.59, 1.0, smoothstep(.01, .13, min(edge.x, edge.y)));
		vec3 room = mix(color * .50 + vec3(.056, .040, .026),
			vec3(.17, .135, .098) * (.72 + slats * .28), sunshade) * reveal;
		vec3 reflection = mix(vec3(.064, .083, .090), vec3(.225, .294, .346), sky);
		ALBEDO = mix(room, reflection, fresnel * mix(1.0, .43, evening));
		METALLIC = .12;
		ROUGHNESS = .24 + selection * .12;
		float occupied = COLOR.a < .75 ? 1.0 : smoothstep(.43, .76, selection);
		EMISSION = vec3(.62, .33, .13) * evening * occupied * reveal
			* (1.0 - sunshade * (.36 + slats * .14)) * (1.0 - fresnel * .38);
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
