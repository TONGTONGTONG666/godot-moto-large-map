shader_type spatial;
render_mode unshaded, cull_back;

uniform sampler2D rear_view : source_color, filter_linear_mipmap, repeat_disable;

void fragment() {
	vec2 view_uv = vec2(1.0 - UV.x, UV.y);
	vec2 from_center = view_uv - 0.5;
	view_uv = 0.5 + from_center * (0.89 + dot(from_center, from_center) * 0.25);
	view_uv.x = view_uv.x * 0.74 + mix(0.03, 0.23, UV2.x);
	vec3 image = texture(rear_view, view_uv).rgb;
	float edge = smoothstep(0.33, 0.58, length(from_center));
	ALBEDO = image * vec3(0.80, 0.90, 1.0) * (0.91 - edge * 0.26);
}
