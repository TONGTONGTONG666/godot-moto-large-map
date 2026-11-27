shader_type canvas_item;
render_mode unshaded;

uniform sampler2D scene : hint_screen_texture, filter_linear, repeat_disable;
uniform float rain_intensity : hint_range(0.0, 1.0) = 0.0;
uniform float speed_norm : hint_range(0.0, 1.0) = 0.0;
uniform float time_sec = 0.0;
uniform float streak_strength : hint_range(0.0, 1.0) = 0.0;
uniform float view_aspect = 1.0;
uniform float cell_aspect = 1.0;

varying vec2 drop_offset;
varying flat vec2 drop_flow;
varying flat vec2 drop_data;

void vertex() {
	vec2 centered = INSTANCE_CUSTOM.xy - 0.5;
	float edge = smoothstep(0.27, 0.55, length(centered));
	float frequency = floor(mix(48.0, 116.0, INSTANCE_CUSTOM.w)) / 128.0;
	float life = fract(time_sec * frequency + INSTANCE_CUSTOM.z * 3.77);
	float fade = smoothstep(0.0, 0.13, life) * (1.0 - smoothstep(0.76, 1.0, life));
	float amount = clamp((rain_intensity * (0.35 + edge * 0.58) - INSTANCE_CUSTOM.z) * 12.0, 0.0, 1.0);
	float radius = mix(0.038, 0.115, INSTANCE_CUSTOM.w);

	vec2 outward = normalize(centered * vec2(view_aspect, 1.0));
	drop_flow = normalize(vec2(0.08, 1.0) + outward * (speed_norm * 1.65));
	vec2 side = vec2(drop_flow.y, -drop_flow.x);
	float tail_length = mix(0.16, 0.38, streak_strength);
	drop_offset = vec2(VERTEX.x * radius * 2.0, mix(-tail_length, radius * 1.5, UV.y));
	drop_data = vec2(amount * fade * edge, radius);
	vec2 drift = drop_flow * (life - 0.5) * 0.28;
	vec2 jitter = (INSTANCE_CUSTOM.wz - 0.5) * 0.21;
	vec2 position = side * drop_offset.x + drop_flow * drop_offset.y + drift + jitter;
	// 在顶点阶段收起未激活的水珠，只对稀疏的水珠和尾迹运行片元着色。
	VERTEX = drop_data.x > 0.005 ? position / vec2(cell_aspect, 1.0) : vec2(0.0);
}

void fragment() {
	float across = drop_offset.x;
	float along = drop_offset.y;
	float radius = drop_data.y;
	vec2 oval = vec2(across, along * mix(0.94, 0.68, streak_strength)) / radius;
	float body = 1.0 - smoothstep(0.29, 1.0, dot(oval, oval));
	float tail = (1.0 - smoothstep(0.0, radius * 0.55, abs(across)))
		* smoothstep(-mix(0.16, 0.38, streak_strength), -0.025, along)
		* (1.0 - smoothstep(-0.07, 0.025, along))
		* mix(0.18, 0.77, streak_strength);
	float mask = max(body, tail) * drop_data.x;
	if (mask <= 0.005) {
		discard;
	}

	vec2 side = vec2(drop_flow.y, -drop_flow.x);
	vec2 bend = side * across * (body + tail) + drop_flow * along * body;
	vec3 refracted = texture(scene, SCREEN_UV + bend * 0.085 / vec2(view_aspect, 1.0)).rgb;
	float glint = clamp(-oval.y, 0.0, 0.65) * body * 0.12;
	COLOR = vec4(refracted + glint * vec3(0.67, 0.82, 1.0), mask);
}
