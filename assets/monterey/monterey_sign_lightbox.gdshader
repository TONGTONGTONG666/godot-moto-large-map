shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D emissive_mask : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float energy = .2;

void fragment() {
	vec2 sign_uv = UV;
	// 部分灯箱网格的可见面朝里，背面只在当前图集格内翻回文字方向。
	if (!FRONT_FACING) {
		float cell = floor(UV.x * 4.0);
		sign_uv.x = (cell + 1.0 - fract(UV.x * 4.0)) * .25;
	}
	ALBEDO = texture(atlas, sign_uv).rgb;
	EMISSION = texture(emissive_mask, sign_uv).rgb * energy;
	ROUGHNESS = .39;
	SPECULAR = .34;
}
