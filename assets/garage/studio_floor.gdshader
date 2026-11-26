shader_type spatial;
render_mode cull_disabled, unshaded;

uniform vec4 backdrop : source_color = vec4(0.108, 0.119, 0.121, 1.0);
uniform vec4 floor_light : source_color = vec4(0.229, 0.251, 0.248, 1.0);
uniform vec4 grid_color : source_color = vec4(0.272, 0.297, 0.292, 1.0);

varying vec3 studio_position;

void vertex() {
	studio_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float radius = length(studio_position.xz);
	float pool = exp(-0.13 * radius * radius);
	vec2 grid_uv = studio_position.xz * 2.0;
	vec2 grid_distance = abs(fract(grid_uv - 0.5) - 0.5);
	vec2 grid = 1.0 - smoothstep(vec2(0.0), max(fwidth(grid_uv), vec2(0.001)), grid_distance);
	float backdrop_fade = smoothstep(0.0, 6.6, studio_position.y);
	vec3 base = backdrop.rgb * mix(1.0, 0.34, backdrop_fade);
	float deck_shadow = smoothstep(1.24, 1.56, radius);
	float grid_mask = max(grid.x, grid.y) * pool * deck_shadow;
	vec3 lit_floor = mix(base, floor_light.rgb, pool * deck_shadow);
	ALBEDO = mix(lit_floor, grid_color.rgb, 0.12 * grid_mask);
}
