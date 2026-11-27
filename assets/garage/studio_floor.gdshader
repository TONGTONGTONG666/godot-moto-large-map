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
	vec2 at = studio_position.xz;
	float radius = length(at);
	float pool = exp(-0.13 * dot(at, at));
	vec2 grid_uv = at * 2.0;
	vec2 grid_distance = abs(fract(grid_uv - 0.5) - 0.5);
	vec2 grid = 1.0 - smoothstep(vec2(0.0), max(fwidth(grid_uv), vec2(0.001)), grid_distance);
	float backdrop_fade = smoothstep(0.0, 6.6, studio_position.y);
	vec3 base = backdrop.rgb * mix(1.0, 0.34, backdrop_fade);
	// 灯箱在环氧地坪上的虚像沿视线移动，宽边缘模拟半哑光扩散。
	vec3 room_view = mat3(INV_VIEW_MATRIX) * VIEW;
	vec2 projected = at - room_view.xz * (2.6 / max(room_view.y, .25));
	vec2 turn = mat2(vec2(.91, .41), vec2(-.41, .91)) * projected;
	vec2 softbox = 1.0 - smoothstep(vec2(.38, .74), vec2(.91, 1.45),
		abs(turn + vec2(.8, 1.0)));
	float warm = exp(-.25 * dot(at - vec2(2.0, -2.7), at - vec2(2.0, -2.7)));
	float cool = exp(-.19 * dot(at + vec2(2.5, -1.2), at + vec2(2.5, -1.2)));
	float edge = smoothstep(1.17, 1.63, radius) * (1.0 - smoothstep(.03, .23, studio_position.y));
	vec2 grit_uv = at * vec2(17.0, 107.0);
	float grain = fract(dot(fract(floor(grit_uv) * vec2(.173, .131)), vec2(7.19, 4.73))) - .5;
	float detail = 1.0 - smoothstep(.38, 1.3, max(fwidth(grit_uv.x), fwidth(grit_uv.y)));
	vec3 floor_finish = floor_light.rgb * pool * .71
		+ vec3(.13, .070, .032) * warm + vec3(.018, .106, .12) * cool;
	floor_finish += vec3(.34, .29, .22) * softbox.x * softbox.y * .44
		+ grain * detail * .016;
	ALBEDO = base + floor_finish * edge;
	ALBEDO = mix(ALBEDO, grid_color.rgb, .20 * max(grid.x, grid.y) * pool * edge);
}
