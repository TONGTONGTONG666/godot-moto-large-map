shader_type spatial;

uniform int finish_kind : hint_enum("Grip", "Stipple", "Brushed", "Turned", "Bezel", "Handlebar");
uniform vec4 tint : source_color = vec4(1.0);
uniform float metal = 0.0;
uniform float base_roughness = 0.5;
uniform vec3 grip_center;
uniform float grip_sweep = 0.23;
uniform vec3 cap_center;
uniform vec3 cap_normal = vec3(0.0, 1.0, 0.0);

varying vec3 part_position;
varying vec3 part_normal;

void vertex() {
	part_position = VERTEX;
	part_normal = NORMAL;
}

float grain_hash(vec2 cell) {
	vec3 seed = fract(vec3(cell.xyx) * 0.1031);
	seed += dot(seed, seed.yzx + 33.33);
	return fract((seed.x + seed.y) * seed.z);
}

float grain_at(vec2 position) {
	vec2 cell = floor(position);
	vec2 blend = smoothstep(vec2(0.0), vec2(1.0), fract(position));
	float low = mix(grain_hash(cell), grain_hash(cell + vec2(1.0, 0.0)), blend.x);
	float high = mix(grain_hash(cell + vec2(0.0, 1.0)), grain_hash(cell + vec2(1.0)), blend.x);
	vec2 footprint = fwidth(position);
	return mix(mix(low, high, blend.y), 0.5, smoothstep(0.45, 1.25, max(footprint.x, footprint.y)));
}

float groove(float phase) {
	float width = fwidth(phase);
	float distance_to_seam = abs(fract(phase + 0.5) - 0.5);
	float line = 1.0 - smoothstep(0.06, 0.12 + min(width, 0.25), distance_to_seam);
	return mix(line, 0.23, smoothstep(0.32, 0.86, width));
}

float short_scratches(vec2 metres) {
	vec2 pattern = metres * vec2(49.0, 340.0);
	vec2 footprint = fwidth(pattern);
	float fade = 1.0 - smoothstep(0.39, 1.23, max(footprint.x, footprint.y));
	vec2 cell = floor(pattern);
	vec2 offset = fract(pattern) - 0.5;
	float start = grain_hash(cell + vec2(3.0, 44.0));
	float scatter = grain_hash(cell + vec2(79.0, 12.0));
	offset.y += (start - 0.5) * 0.65 + offset.x * (scatter - 0.5) * 0.19;
	float stroke = (1.0 - smoothstep(0.037, 0.13 + footprint.y * 0.35, abs(offset.y)))
		* (1.0 - smoothstep(0.095, 0.48, abs(offset.x)));
	return stroke * smoothstep(0.62, 0.83, start) * fade;
}

void fragment() {
	vec3 point = part_position;
	vec2 edge_mask = vec2(1.0) - COLOR.rg;
	float brightness = 1.0;
	float roughness = base_roughness;
	float relief = 0.0;
	float specular = 0.5;
	float burnish = 0.0;
	float residue = 0.0;
	float polish_coat = 0.0;
	if (finish_kind == 0) {
		float side = sign(point.x);
		vec3 offset = point - vec3(side * grip_center.x, grip_center.yz);
		float axial = cos(grip_sweep) * offset.x - side * sin(grip_sweep) * offset.z;
		float radial_z = side * sin(grip_sweep) * offset.x + cos(grip_sweep) * offset.z;
		float wrap = atan(radial_z, offset.y) * 3.5014;
		float pitch = axial * 171.0;
		float tread = max(groove(pitch + wrap), groove(pitch - wrap));
		float collar = smoothstep(0.043, 0.048, abs(axial));
		tread = mix(tread, groove(pitch), collar);
		float dulling = grain_at(vec2(axial, point.y + radial_z) * 370.0);
		float dust = grain_at(vec2(axial * 0.55, offset.y - radial_z) * 170.0);
		brightness = mix(0.92 + 0.17 * dulling + dust * 0.14, 0.53 + dust * 0.19, tread);
		roughness += (tread - 0.28) * 0.13;
		relief = -0.00027 * tread + (dulling - 0.5) * 0.00009;
		specular = 0.29;
	} else if (finish_kind == 1) {
		float cast_alloy = smoothstep(0.12, 0.56, metal);
		float grain_scale = mix(1000.0, 710.0, cast_alloy);
		vec3 weights = abs(normalize(part_normal));
		weights *= weights;
		weights /= dot(weights, vec3(1.0));
		float grain = dot(weights, vec3(grain_at(point.zy * grain_scale), grain_at(point.xz * grain_scale),
			grain_at(point.xy * grain_scale)));
		float handling = grain_at(vec2(point.x + 0.31 * point.y, point.z - 0.35 * point.y) * 165.0);
		brightness = mix(0.94, 0.87, cast_alloy) + mix(0.12, 0.25, cast_alloy) * grain;
		roughness += (0.5 - grain) * 0.14;
		relief = mix(0.000045, 0.00008, cast_alloy) * (grain - 0.5);
		specular = mix(0.27, 0.49, cast_alloy);
		burnish = edge_mask.x * smoothstep(0.38, 0.73, handling);
		residue = edge_mask.y * smoothstep(0.25, 0.68, handling);
	} else if (finish_kind == 3 || finish_kind == 4) {
		vec3 offset = point - cap_center;
		float depth = dot(offset, cap_normal);
		vec3 radial = offset - cap_normal * depth;
		vec2 face = vec2(radial.x, dot(radial, cross(vec3(1.0, 0.0, 0.0), cap_normal)));
		float radius = length(face);
		float machining = grain_at(vec2(radius * 1080.0, 4.7));
		float handling = grain_at(face * 97.0 + 6.2);
		float arc = grain_at(face / max(radius, 0.003) * 8.0 + 9.3);
		float edge;
		float seam;
		if (finish_kind == 4) {
			float front = smoothstep(0.014, 0.021, depth);
			edge = smoothstep(0.064, 0.0665, radius) * (1.0 - smoothstep(0.0685, 0.072, radius)) * front;
			seam = smoothstep(0.060, 0.063, radius) * (1.0 - smoothstep(0.0645, 0.0675, radius));
		} else {
			float lip = smoothstep(0.0285, 0.0317, radius) * (1.0 - smoothstep(0.033, 0.036, radius));
			float shoulder = smoothstep(0.045, 0.048, radius) * (1.0 - smoothstep(0.0495, 0.052, radius));
			edge = max(lip, shoulder * smoothstep(0.003, 0.008, depth));
			float gasket = smoothstep(0.032, 0.035, radius) * (1.0 - smoothstep(0.037, 0.041, radius));
			seam = max(gasket, smoothstep(0.049, 0.053, radius) * (1.0 - smoothstep(0.001, 0.007, depth)));
		}
		brightness = 0.77 + 0.25 * machining + 0.18 * handling;
		roughness += (0.5 - machining) * 0.15 + (0.5 - handling) * 0.15;
		float scratch = short_scratches(vec2(face.x + face.y * 0.39, face.y - face.x * 0.39));
		brightness += scratch * 0.21;
		roughness += scratch * 0.16;
		relief = 0.000065 * (machining - 0.5) - scratch * 0.000035;
		burnish = edge * (0.23 + 0.72 * smoothstep(0.34, 0.76, arc));
		residue = seam * smoothstep(0.25, 0.72, arc);
	} else {
		vec2 tool_path = vec2(point.x * 32.0 + point.z * 19.0, (point.y + 0.60 * point.z) * 680.0);
		float brushing = grain_at(tool_path);
		float polish = grain_at(tool_path * vec2(1.8, 0.11) + 7.0);
		vec2 face = vec2(point.x + point.z * 0.63, point.y + point.z * 0.60);
		float scratch = short_scratches(face + vec2(face.y * 0.35, -face.x * 0.35));
		brightness = 0.77 + 0.31 * brushing + 0.15 * polish + scratch * 0.18;
		roughness += (0.5 - brushing) * 0.24 + (0.5 - polish) * 0.16 + scratch * 0.15;
		relief = 0.00010 * (brushing - 0.5) - scratch * 0.000033;
		burnish = edge_mask.x * smoothstep(0.38, 0.72, polish);
		residue = edge_mask.y * smoothstep(0.25, 0.68, polish);
		if (finish_kind == 5) {
			float facets = smoothstep(.64, .90, grain_at(face * 780.0 + 3.7));
			relief += .00018 * facets;
			roughness -= .12 * facets;
			brightness += .075 * facets;
			polish_coat = .24 + .14 * polish;
			float clamp_joint = abs(abs(abs(point.x) - 0.065) - 0.016);
			float clamp_residue = 1.0 - smoothstep(0.0015, 0.008, clamp_joint);
			residue = clamp_residue * (0.18 + 0.58 * smoothstep(0.33, 0.73, polish));
		}
	}
	vec3 across = cross(dFdy(VERTEX), NORMAL);
	vec3 along = cross(NORMAL, dFdx(VERTEX));
	float area = dot(dFdx(VERTEX), across);
	if (abs(area) > 0.00000001) {
		NORMAL = normalize(NORMAL - (dFdx(relief) * across + dFdy(relief) * along) / area);
	}
	ALBEDO = tint.rgb * brightness * (1.0 + 0.30 * burnish - 0.38 * residue)
		* mix(vec3(1.0), vec3(1.06, 1.0, 0.88), residue);
	METALLIC = metal * (1.0 - 0.27 * residue);
	ROUGHNESS = clamp(roughness - 0.13 * burnish + 0.21 * residue, 0.12, 0.95);
	SPECULAR = specular;
	CLEARCOAT = polish_coat;
	CLEARCOAT_ROUGHNESS = .15;
}
