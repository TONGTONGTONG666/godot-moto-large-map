shader_type spatial;

uniform sampler2D scrub : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D stone : source_color, repeat_enable, filter_linear_mipmap_anisotropic;

varying vec3 ground_position;
varying vec3 ground_normal;

void vertex() {
	ground_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	ground_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 p = ground_position;
	vec3 normal = normalize(ground_normal);
	vec3 weights = pow(abs(normal), vec3(4.0));
	weights /= max(dot(weights, vec3(1.0)), 0.001);
	vec3 rock = texture(stone, p.zy * 0.12).rgb * weights.x
		+ texture(stone, p.xz * 0.12).rgb * weights.y
		+ texture(stone, p.xy * 0.12).rgb * weights.z;
	vec3 grass = texture(scrub, p.xz * 0.18).rgb;
	float fold = sin(p.x * 0.034 + p.z * 0.018) * cos(p.z * 0.071) * 0.5 + 0.5;
	float meadow = smoothstep(0.64, 0.93, normal.y);
	vec3 land = mix(rock, grass * vec3(0.80, 1.02, 0.79), meadow);
	float alpine = (1.0 - smoothstep(-1110.0, -760.0, p.z)) * smoothstep(118.0, 153.0, p.y + 9.0 * fold);
	vec3 slate = rock * vec3(0.61, 0.70, 0.80);
	vec3 snow = vec3(0.77, 0.85, 0.91) * mix(0.68, 0.96, fold);
	land = mix(land, mix(slate, snow, smoothstep(0.33, 0.80, normal.y)), alpine);
	float seam = sin(p.y * 0.83 + sin(p.x * 0.059 + p.z * 0.013) * 0.67) * 0.5 + 0.5;
	float canyon = smoothstep(790.0, 1140.0, p.z);
	vec3 sandstone = rock * mix(vec3(1.34, 0.56, 0.35), vec3(1.84, 0.98, 0.68), seam);
	vec3 clay = mix(grass * vec3(1.44, 0.85, 0.56), sandstone, 0.68 + fold * 0.27);
	land = mix(land, mix(sandstone, clay, meadow), canyon);
	float beach = (1.0 - smoothstep(1.0, 10.0, p.y)) * smoothstep(0.50, 0.92, normal.y);
	vec3 sand = vec3(0.76, 0.71, 0.55) * mix(0.7, 1.10, rock.r);
	ALBEDO = mix(land, sand, beach);
	ROUGHNESS = mix(0.94, 0.66, alpine);
}
