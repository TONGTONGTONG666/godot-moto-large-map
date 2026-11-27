shader_type spatial;
render_mode cull_disabled;

uniform float night_reflection : hint_range(0.0, 1.0) = 0.0;
uniform vec3 sun_direction = vec3(-0.86, 0.39, -0.31);
varying vec3 world_at;

void vertex() {
	world_at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_at.xz;
	float r = length((p - vec2(3160.0, -48.0)) / vec2(437.0, 220.0));
	if (r > 1.04) {
		discard;
	}
	float gust = sin(dot(p, vec2(0.041, 0.083)) + TIME * 0.29);
	vec2 wind = vec2(0.88, 0.47);
	vec2 crosswind = vec2(-0.37, 0.93);
	float swell = cos(dot(p, wind) * 0.83 - TIME * 1.27 + gust * 1.16);
	float ripple = cos(dot(p, crosswind) * 1.92 + TIME * 1.68 - gust * 0.86);
	float capillary = cos(dot(p, vec2(3.23, -1.56)) - TIME * 2.11 + swell * 0.5);
	vec2 slope = wind * swell * 0.027 + crosswind * ripple * 0.022
		+ vec2(0.77, -0.64) * capillary * (0.011 + 0.004 * gust);
	vec3 normal = normalize(vec3(slope.x, 1.0, slope.y));
	vec3 eye = normalize(mat3(INV_VIEW_MATRIX) * VIEW);
	vec3 ray = reflect(-eye, normal);
	float facing = max(dot(normal, eye), 0.0);
	float fresnel = 0.021 + 0.979 * pow(1.0 - facing, 5.0);

	// 按湖盆深度和折射后的水下光程逐色吸收，浅滩保留湖床的暖绿色。
	float depth = mix(9.5, 0.18, smoothstep(0.77, 1.02, r));
	float light_path = depth / max(0.66, abs(refract(-eye, normal, 0.75).y));
	vec3 transmission = exp(-vec3(0.81, 0.29, 0.23) * light_path);
	vec3 bed = vec3(0.21, 0.38, 0.18) * (0.93 + 0.07 * ripple);
	vec3 water = mix(vec3(0.021, 0.119, 0.158), bed, transmission);
	float sky_height = sqrt(clamp(ray.y, 0.0, 1.0));
	vec3 sky = mix(vec3(0.59, 0.75, 0.79), vec3(0.12, 0.34, 0.60), sky_height);
	sky = mix(sky, mix(vec3(0.115, 0.17, 0.26), vec3(0.014, 0.034, 0.083), sky_height), night_reflection);
	float sunward = max(dot(ray, normalize(sun_direction)), 0.0);
	float glint = (pow(sunward, 154.0) * 0.53 + pow(sunward, 28.0) * 0.051)
		* (1.0 - night_reflection) * (0.84 + 0.16 * capillary);

	ALBEDO = water * mix(1.0, 0.25, night_reflection) * (1.0 - fresnel);
	EMISSION = sky * fresnel * 0.76 + vec3(1.0, 0.67, 0.32) * glint;
	NORMAL = mat3(VIEW_MATRIX) * normal;
	ROUGHNESS = mix(0.115, 0.22, smoothstep(0.83, 1.04, r));
	SPECULAR = 0.55;
}
