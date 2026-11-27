shader_type spatial;
render_mode cull_disabled;

uniform sampler2D pebble_bed : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float night_reflection : hint_range(0.0, 1.0) = 0.0;
varying vec3 world_at;

void vertex() {
	world_at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float across = UV.x;
	float flow = UV.y - TIME * 1.36;
	float eddies = UV.y - TIME * 0.64;
	float swell = flow * 2.21 + sin(across * 16.0 + flow * 0.19) * 1.38;
	float riffle = eddies * 5.63 - across * 54.0 + sin(eddies * 0.42 + across * 21.0);
	vec2 slope = vec2(
		0.024 * sin(swell * 0.74 + across * 11.0) + 0.038 * cos(riffle),
		0.055 * cos(swell) + 0.018 * sin(riffle)
	);
	vec3 normal = normalize(NORMAL + TANGENT * slope.x + BINORMAL * slope.y);
	vec3 eye = normalize(VIEW);
	float fresnel = 0.024 + 0.976 * pow(1.0 - max(dot(normal, eye), 0.0), 5.0);
	vec3 ray = mat3(INV_VIEW_MATRIX) * reflect(-eye, normal);
	float sky_height = sqrt(clamp(ray.y, 0.0, 1.0));
	vec3 sky = mix(vec3(0.49, 0.64, 0.69), vec3(0.13, 0.31, 0.48), sky_height);
	sky = mix(sky, vec3(0.036, 0.066, 0.13) * (1.0 - 0.54 * sky_height), night_reflection);
	float shelf = smoothstep(0.30, 0.93, abs(across + 0.06 * sin(UV.y * 0.12)));
	vec3 beds = texture(pebble_bed, world_at.xz * 0.41 + slope * 0.60).rgb;
	vec3 pebbles = vec3(0.36, 0.28, 0.16) * (0.46 + beds * 1.43);
	vec3 transmission = exp(-vec3(1.42, 0.79, 0.64) * mix(4.3, 0.31, shelf));
	vec3 water = mix(vec3(0.028, 0.154, 0.139), pebbles, transmission);

	// 水闸落差下方先形成泡沫团，再被水流拉成条带，逐渐散开。
	float gate = smoothstep(-30.2, -27.1, world_at.z) * (1.0 - smoothstep(-20.0, 3.0, world_at.z));
	float lanes = 0.62 + 0.38 * sin(across * 31.9 + 0.65 * sin(flow * 0.68));
	float lace = sin(flow * 3.2 + sin(across * 75.0) * 2.1) * 0.26 + sin(riffle * 1.42) * 0.19;
	float crest = smoothstep(0.15, 0.64, cos(swell) * 0.57 + lace);
	float foam = gate * (0.23 + 0.77 * crest) * lanes * (1.0 - smoothstep(0.64, 0.98, abs(across)));
	ALBEDO = mix(water * (1.0 - fresnel * 0.59), vec3(0.72, 0.83, 0.78), foam)
		* mix(1.0, 0.39, night_reflection);
	EMISSION = sky * fresnel * 0.55 * (1.0 - foam);
	NORMAL = normal;
	ROUGHNESS = 0.19 + shelf * 0.10 + foam * 0.34;
	SPECULAR = 0.55;
}
