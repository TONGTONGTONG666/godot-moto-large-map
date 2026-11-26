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
	float reflectivity = .24 + .61 * (1. - facing) * (1. - facing);
	float sky_height = (mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL)).y;
	vec3 reflected = mix(vec3(.042, .053, .053), vec3(.164, .209, .229),
		smoothstep(-.19, .48, sky_height));

	// Shallow parallax keeps the shelves behind the glass as the rider passes.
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
	vec3 room = mix(COLOR.rgb * .52, timber, .55) * (.44 + ceiling * .46);
	room += (stock_color * visible_stock * .63 + timber * shelf_edge * .54) * shelving * detail;
	float counter = smoothstep(.16, .21, room_uv.y) * (1. - smoothstep(.27, .35, room_uv.y));
	room += timber * counter * (.14 + seed * .30);
	float edge = min(min(uv.x, 1. - uv.x), min(uv.y, 1. - uv.y));
	room *= mix(.58, 1., smoothstep(.01, .19, edge));
	float frame = 1. - smoothstep(.012, .028 + fwidth(uv.x), edge);
	float flat_face = step(.5, abs(pane_normal.z));
	ALBEDO = mix(mix(room, reflected + COLOR.rgb * .19, reflectivity), COLOR.rgb * .58,
		max(frame, 1. - flat_face));
	ROUGHNESS = .26 + seed * .065 + frame * .19;
	METALLIC = .12;
	float lighting = .26 + .74 * smoothstep(.26, .84, seed);
	vec3 interior_light = room * .37 + (ceiling * .63 + counter * detail * .31) * vec3(.24, .148, .073);
	EMISSION = interior_light * evening * lighting * (1. - frame) * flat_face;
}
