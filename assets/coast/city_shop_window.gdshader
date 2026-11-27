shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform float evening : hint_range(0.0, 1.0) = 0.0;

varying vec3 pane_point;
varying vec3 pane_normal;
varying vec3 window_origin;
varying float pane_width;

float window_seed(vec2 p) {
	vec3 state = fract(p.xyx * vec3(.1031, .11369, .13787));
	state += dot(state, state.yzx + 19.19);
	return fract((state.x + state.y) * state.z);
}

void vertex() {
	pane_point = VERTEX + .5;
	pane_normal = NORMAL;
	window_origin = MODEL_MATRIX[3].xyz;
	pane_width = length(MODEL_MATRIX[0].xyz);
}

void fragment() {
	vec2 uv = pane_point.xy;
	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0., 1.);
	float reflectivity = (.16 + .64 * (1. - facing) * (1. - facing)) * mix(1., .40, evening);
	float sky_height = (mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL)).y;
	vec3 reflected = mix(vec3(.045, .062, .065), vec3(.215, .287, .327),
		smoothstep(-.19, .48, sky_height));

	// 两层视差区分近处柜台和玻璃后方的货架。
	vec2 room_ray = vec2(dot(VIEW, TANGENT) * sign(pane_normal.z), -dot(VIEW, BINORMAL));
	vec2 offset = clamp(room_ray / max(.38, facing), vec2(-1.), vec2(1.)) * .096;
	vec2 room_uv = uv + offset;
	float seed = window_seed(floor(window_origin.xz * 3.) + window_origin.y);
	float detail = 1. - smoothstep(.012, .033, max(fwidth(uv.x), fwidth(uv.y)));
	float ceiling = smoothstep(.72, .90, room_uv.y);
	float shelving = mix(.27, 1., smoothstep(.13, .64, seed))
		* (1. - smoothstep(.51, .85, room_uv.y));
	vec2 cells = room_uv * vec2(max(4., pane_width * (2.2 + 2.5 * seed)), mix(3.3, 4.5, seed));
	cells.x += floor(cells.y) * .38;
	vec2 cell = fract(cells);
	float stock = window_seed(floor(cells) + seed * 41.);
	float item_width = .26 + fract(stock * 17.3) * .51;
	float item_height = .26 + stock * .62;
	float visible_stock = step(.29, stock) * smoothstep(.11, .18, cell.x)
		* (1. - smoothstep(item_width, item_width + .085, cell.x))
		* (1. - smoothstep(item_height - .07, item_height, cell.y));
	float shelf_edge = 1. - smoothstep(.034, .091, min(cell.y, 1. - cell.y));
	vec3 timber = mix(vec3(.092, .062, .039), vec3(.162, .129, .088), seed);
	vec3 stock_color = mix(vec3(.094, .080, .062), vec3(.217, .177, .126), fract(stock * 9.8));
	vec3 room = mix(COLOR.rgb * .59, timber, .51) * (.60 + ceiling * .42);
	room += (stock_color * visible_stock * .74 + timber * shelf_edge * .61) * shelving * detail;
	float counter_y = uv.y + offset.y * .41;
	float counter = smoothstep(.16, .21, counter_y) * (1. - smoothstep(.27, .35, counter_y));
	room += timber * counter * (.26 + seed * .34);
	float edge = min(min(uv.x, 1. - uv.x), min(uv.y, 1. - uv.y));
	room *= mix(.58, 1., smoothstep(.01, .19, edge));
	float frame = 1. - smoothstep(.012, .028 + fwidth(uv.x), edge);
	float flat_face = step(.5, abs(pane_normal.z));
	ALBEDO = mix(mix(room, reflected + COLOR.rgb * .19, reflectivity), COLOR.rgb * .58,
		max(frame, 1. - flat_face));
	ROUGHNESS = .26 + seed * .065 + frame * .19;
	METALLIC = .12;
	float lighting = .26 + .74 * smoothstep(.26, .84, seed);
	vec3 interior_light = room * .52 + (ceiling * .54 + counter * detail * .43) * vec3(.34, .194, .081);
	EMISSION = interior_light * evening * lighting * (1. - frame) * flat_face;
}
