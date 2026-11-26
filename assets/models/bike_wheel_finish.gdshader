shader_type spatial;

uniform int finish : hint_enum("Road", "Sport", "Block", "Rotor");
uniform vec4 rubber : source_color = vec4(0.15, 0.15, 0.16, 1.0);
uniform vec4 steel : source_color = vec4(0.56, 0.57, 0.58, 1.0);
instance uniform vec2 tire_section = vec2(0.06, 0.30);
instance uniform float rotor_radius = 0.15;

varying vec3 wheel_point;
varying vec3 wheel_normal;

void vertex() {
	wheel_point = VERTEX;
	wheel_normal = NORMAL;
}

float groove(float phase, float half_width) {
	float footprint = fwidth(phase);
	float distance_to_center = abs(fract(phase + 0.5) - 0.5);
	return (1.0 - smoothstep(half_width, half_width + 0.025 + footprint, distance_to_center))
		* (1.0 - smoothstep(0.25, 0.75, footprint));
}

float brushing(float phase) {
	return cos(TAU * phase) * (1.0 - smoothstep(0.15, 0.65, fwidth(phase)));
}

void fragment() {
	float radius = length(wheel_point.yz);
	float relief = 0.0;
	if (finish == 3) {
		float track = radius / rotor_radius;
		float fine = 0.59 * brushing(radius * 1520.0) + 0.41 * brushing(radius * 463.0 + 0.18);
		float sweep = smoothstep(0.74, 0.82, track) * (1.0 - smoothstep(0.965, 1.0, track));
		vec3 color = steel.rgb * (0.88 + 0.16 * sweep + 0.095 * fine);
		ALBEDO = color * mix(vec3(1.03, 0.91, 0.79), vec3(1.0), sweep);
		METALLIC = 0.81;
		ROUGHNESS = 0.40 - 0.08 * sweep + 0.06 * fine;
		relief = 0.000045 * fine;
	} else {
		float shoulder = abs(wheel_point.x) / tire_section.x;
		float crown = smoothstep(0.69, 0.92, radius / tire_section.y)
			* smoothstep(0.37, 0.68, 1.0 - abs(normalize(wheel_normal).x));
		float turn = atan(wheel_point.z, wheel_point.y) / TAU;
		float pitch = finish == 1 ? 23.0 : 33.0;
		float chevron = turn * pitch + 1.53 * shoulder * shoulder;
		float diagonal = groove(chevron, finish == 1 ? 0.038 : 0.06)
			* smoothstep(0.06, 0.23, shoulder) * (1.0 - smoothstep(0.79, 0.99, shoulder));
		float branch = groove(chevron + 0.43 + shoulder * 0.53, 0.038) * smoothstep(0.43, 0.72, shoulder);
		float block_gap = groove(turn * 36.0 + 0.40 * shoulder, 0.13) * smoothstep(0.1, 0.35, shoulder);
		float cuts = (finish == 2 ? block_gap : max(diagonal, branch * 0.81)) * crown;
		float molded_rings = 0.06 * brushing(radius * 102.0) * (1.0 - crown);
		ALBEDO = rubber.rgb * (0.91 + 0.14 * crown + molded_rings - 0.45 * cuts);
		ROUGHNESS = 0.87 - 0.10 * crown + 0.13 * cuts;
		SPECULAR = 0.28;
		relief = -0.00038 * cuts;
	}
	vec3 across = cross(dFdy(VERTEX), NORMAL);
	vec3 along = cross(NORMAL, dFdx(VERTEX));
	float area = dot(dFdx(VERTEX), across);
	if (abs(area) > 0.00000001) {
		NORMAL = normalize(NORMAL - (dFdx(relief) * across + dFdy(relief) * along) / area);
	}
}
