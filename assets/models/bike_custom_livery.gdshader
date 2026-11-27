shader_type spatial;
render_mode cull_disabled;

uniform int pattern;
uniform mat4 part_to_bike;
uniform vec4 paint : source_color = vec4(1.0);
uniform sampler2D factory_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_factory_texture;
uniform float paint_metallic;
uniform float paint_roughness;
uniform vec4 rim_edge : source_color = vec4(1.0);
uniform float rim_radius;

varying vec3 bike_position;
varying vec3 bike_normal;

void vertex() {
	bike_position = (part_to_bike * vec4(VERTEX, 1.0)).xyz;
	bike_normal = mat3(part_to_bike) * NORMAL;
}

float band(float distance_to_center, float width) {
	float feather = max(fwidth(distance_to_center), 0.001);
	return 1.0 - smoothstep(width - feather, width + feather, abs(distance_to_center));
}

void fragment() {
	vec3 base = paint.rgb;
	if (use_factory_texture) {
		base *= texture(factory_texture, UV).rgb;
	}
	vec3 at = bike_position;
	float side = smoothstep(0.43, 0.85, abs(normalize(bike_normal).x));
	float across = abs(at.x);
	float diagonal = at.y + 0.34 * at.z;
	ALBEDO = base;
	METALLIC = paint_metallic;
	ROUGHNESS = paint_roughness;
	if (pattern == 1) {
		float top = band(across - 0.052, 0.022);
		float flank = max(band(diagonal - 0.88, 0.014), band(diagonal - 0.926, 0.014));
		float stripes = mix(top, flank, side);
		ALBEDO = mix(base, vec3(0.86, 0.9, 0.91), stripes * 0.92);
	} else if (pattern == 2) {
		vec2 cell = vec2(mix(at.x, at.y, side), at.z) * 260.0;
		vec2 weave = fract(cell);
		float direction = mod(floor(cell.x) + floor(cell.y), 2.0);
		float thread = mix(weave.x, weave.y, direction);
		float grain = sin(thread * 3.14159265) * (0.7 + 0.3 * direction);
		float detail = 1.0 - smoothstep(0.30, 0.85, max(fwidth(cell.x), fwidth(cell.y)));
		ALBEDO = mix(vec3(0.016, 0.020, 0.026), base, 0.07) + vec3(mix(0.43, grain, detail) * 0.039);
		METALLIC = 0.35;
		ROUGHNESS = 0.39 - grain * detail * 0.12;
	} else if (pattern == 3) {
		float contour = mix(across - 0.10, diagonal - 0.89, side);
		float neon = band(contour, 0.009);
		float underlay = band(contour, 0.026);
		vec3 tint = mix(vec3(0.025, 0.8, 0.67), vec3(0.37, 0.035, 0.91), smoothstep(-0.72, 0.55, at.z));
		ALBEDO = mix(base, vec3(0.025, 0.039, 0.054), underlay * 0.82);
		ALBEDO = mix(ALBEDO, tint, neon);
		EMISSION = tint * neon * 0.55;
	} else if (pattern == 4) {
		float radius = length(at.yz);
		float edge = band(radius - rim_radius + 0.005, 0.003);
		ALBEDO = mix(base, rim_edge.rgb, edge);
		ROUGHNESS = mix(paint_roughness, 0.31, edge);
	}
}
