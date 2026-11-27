shader_type spatial;
render_mode world_vertex_coords, depth_draw_always, shadows_disabled;

uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform sampler2D ripple_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec4 glitter_sun = vec4(0.0);
uniform float glitter_strength : hint_range(0.0, 2.0) = 1.0;
uniform float night_reflection : hint_range(0.0, 1.0) = 0.0;
uniform vec3 sea_sun_direction = vec3(-0.68, 0.39, -0.62);
varying vec3 world_pos;

void vertex() {
	world_pos = VERTEX;
}

vec3 scene_position(vec2 uv, float depth, mat4 inverse_projection) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(uv, depth) * 2.0 - 1.0;
#else
	vec3 ndc = vec3(uv * 2.0 - 1.0, depth);
#endif
	vec4 point = inverse_projection * vec4(ndc, 1.0);
	return point.xyz / point.w;
}

void fragment() {
	vec2 p = world_pos.xz;
	float depth = texture(depth_texture, SCREEN_UV).r;
	vec3 floor_view = scene_position(SCREEN_UV, depth, INV_PROJECTION_MATRIX);
	vec3 water_up = mat3(VIEW_MATRIX) * vec3(0.0, 1.0, 0.0);
	float thickness = max(0.0, dot(VERTEX - floor_view, water_up));
	float cape = smoothstep(4260.0, 4390.0, p.x) * (1.0 - smoothstep(4750.0, 5000.0, p.x));
	vec2 fetch = texture(ripple_normal, p * 0.014 + vec2(0.18, 0.31)).xy - 0.5;
	vec2 fetch_coarse = texture(ripple_normal, p * 0.0045 + vec2(0.63, -0.27)).xy - 0.5;
	float warp = (fetch.x * 5.8 + fetch_coarse.y * 9.5);
	float swell_a = sin(p.x * 0.13 + p.y * 0.31 + warp - TIME * 1.52);
	float swell_b = sin(p.x * -0.21 + p.y * 0.24 - fetch_coarse.x * 7.4 - TIME * 1.18);
	float swell = swell_a * 0.62 + swell_b * 0.38;
	float crossing = sin(p.x * 0.34 - p.y * 0.22 + fetch.y * 4.6 + TIME * 0.78);
	vec2 ripple_1 = texture(ripple_normal, p * 0.065 + vec2(TIME * 0.009, TIME * 0.006)).xy - 0.5;
	vec2 ripple_2 = texture(ripple_normal, p.yx * 0.11 + vec2(-TIME * 0.008, TIME * 0.005)).xy - 0.5;
	float attenuation = clamp(120.0 / max(-VERTEX.z, 1.0), 0.12, 1.0);
	vec2 swell_normal = vec2(swell * 0.042 + crossing * 0.028, crossing * 0.032 - swell * 0.036);
	vec2 slope = ((ripple_1 + ripple_2) * 0.62 + swell_normal * mix(0.35, 1.0, cape)) * attenuation;

	if (glitter_sun.w > 0.0 && glitter_strength > 0.0) {
		// 按像素覆盖范围滤掉无法分辨的细浪，远处的金光自然连成一线。
		vec2 phase = vec2(dot(p, vec2(8.3, 5.1)), dot(p, vec2(-6.7, 13.1)));
		vec2 bandwidth = fwidth(phase);
		vec3 eye = mat3(INV_VIEW_MATRIX) * VIEW;
		if (normalize(eye + glitter_sun.xyz).y > 0.84) {
			vec2 waves = sin(phase + TIME * vec2(2.3, -3.1) + vec2(swell, crossing))
				* (1.0 - smoothstep(vec2(0.7), vec2(3.1), bandwidth));
			slope += vec2(waves.x + 0.5 * waves.y, waves.y - 0.4 * waves.x) * 0.036;
		}
	}
	vec2 mapped = slope * 2.0;
	vec3 water_normal = normalize(TANGENT * mapped.x + BINORMAL * mapped.y
		+ NORMAL * sqrt(max(0.001, 1.0 - dot(mapped, mapped))));
	float fresnel = 0.021 + 0.979 * pow(1.0 - max(dot(water_normal, VIEW), 0.0), 5.0);

	// 先用垂直深度选水色，再按视线在水中的路程吸收底色。
	vec3 emerald = vec3(0.019, 0.28, 0.185);
	vec3 turquoise = mix(vec3(0.010, 0.186, 0.205), vec3(0.016, 0.219, 0.235), cape);
	vec3 ultramarine = vec3(0.007, 0.035, 0.105);
	vec3 water_color = mix(emerald, turquoise, 1.0 - exp(-thickness * 0.55));
	water_color = mix(water_color, ultramarine, 1.0 - exp(-thickness * 0.072));
	vec3 transmitted = vec3(0.0);
	if (thickness < 5.0 && depth > 0.0) {
		vec2 offset = (water_normal - NORMAL).xy * 0.011 * attenuation;
		offset *= smoothstep(0.025, 0.65, thickness) * (1.0 - smoothstep(3.0, 5.0, thickness));
		vec2 candidate = SCREEN_UV + offset;
		vec2 texel = 1.0 / vec2(textureSize(depth_texture, 0));
		bool safe = all(greaterThan(candidate, texel)) && all(lessThan(candidate, 1.0 - texel));
		if (safe) {
			// 线性采样会混合四个像素，逐一排除比水面更近或露出水面的前景。
			for (int corner = 0; corner < 4; corner++) {
				vec2 tap = candidate + (vec2(float(corner % 2), float(corner / 2)) - 0.5) * texel;
				float tap_depth = textureLod(depth_texture, tap, 0.0).r;
				vec3 scene = scene_position(tap, tap_depth, INV_PROJECTION_MATRIX);
				safe = safe && tap_depth > 0.0 && scene.z <= VERTEX.z
					&& dot(VERTEX - scene, water_up) > 0.01;
			}
		}
		vec2 refracted_uv = safe ? candidate : SCREEN_UV;
		vec3 refracted_floor = scene_position(refracted_uv, textureLod(depth_texture, refracted_uv, 0.0).r,
			INV_PROJECTION_MATRIX);
		float optical_distance = length(refracted_floor - VERTEX);
		vec3 transmittance = exp(-vec3(0.85, 0.32, 0.40) * optical_distance);
		transmitted = textureLod(screen_texture, refracted_uv, 0.0).rgb * transmittance;
		transmitted *= (1.0 - smoothstep(3.0, 5.0, thickness)) * (1.0 - fresnel) * 0.75;
	}

	float edge = 1.0 - smoothstep(0.10, 1.85, thickness + fetch.x * 0.35);
	float breaker = edge * smoothstep(0.10, 0.79, swell * 0.77 + crossing * 0.23 + ripple_1.x * 0.57);
	float wash = (1.0 - smoothstep(0.04, 0.95, thickness))
		* smoothstep(-0.12, 0.71, -swell * 0.53 + crossing * 0.47 + ripple_2.y * 0.61);
	float foam = clamp(breaker * 0.79 + wash * 0.51, 0.0, 0.91);
	vec3 foam_color = mix(vec3(0.27, 0.55, 0.51), vec3(0.81, 0.92, 0.87), breaker);
	vec3 reflection = reflect(-VIEW, water_normal);
	float sky_elevation = max(dot(reflection, water_up), 0.0);
	vec3 sky = mix(vec3(0.44, 0.66, 0.77), vec3(0.073, 0.21, 0.40), smoothstep(0.0, 0.75, sky_elevation));
	sky = mix(sky, vec3(0.014, 0.041, 0.088), night_reflection);
	float sunward = max(dot(water_normal, mat3(VIEW_MATRIX) * normalize(sea_sun_direction)), 0.0);
	float crest = smoothstep(0.50, 0.98, swell) * smoothstep(0.06, 0.60, sunward)
		* (1.0 - smoothstep(0.5, 8.0, thickness)) * (1.0 - night_reflection);

	ALBEDO = mix(water_color * (1.0 - fresnel * 0.76), foam_color, foam);
	EMISSION = (transmitted + sky * fresnel * 0.57 + vec3(0.014, 0.31, 0.19) * crest * 0.55) * (1.0 - foam);
	if (glitter_sun.w > 0.0 && glitter_strength > 0.0) {
		vec3 eye = mat3(INV_VIEW_MATRIX) * VIEW;
		vec3 halfway = normalize(eye + glitter_sun.xyz);
		if (halfway.y > 0.84) {
			float cosine = clamp(dot(water_normal, mat3(VIEW_MATRIX) * halfway), 0.0, 1.0);
			float alpha2 = 0.0042;
			float denom = 1.0 - cosine * cosine * (1.0 - alpha2);
			float ggx = alpha2 / (PI * denom * denom);
			float glint_fresnel = 0.021 + 0.979 * pow(1.0 - clamp(dot(halfway, eye), 0.0, 1.0), 5.0);
			vec3 gold = mix(vec3(1.0, 0.45, 0.13), vec3(1.0, 0.85, 0.56), smoothstep(0.08, 0.52, glitter_sun.y));
			EMISSION += gold * min(3.5, ggx * glint_fresnel) * glitter_sun.w * glitter_strength * (1.0 - foam);
		}
	}
	NORMAL_MAP = vec3(vec2(0.5) + slope, 1.0);
	ROUGHNESS = mix(0.22, 0.135, night_reflection) + foam * 0.5;
	METALLIC = 0.05;
	SPECULAR = 0.6;
	ALPHA = 1.0;
}
