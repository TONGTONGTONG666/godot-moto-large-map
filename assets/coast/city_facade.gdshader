shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://assets/weather/surface.gdshaderinc"
#include "res://assets/coast/window_interior.gdshaderinc"

uniform sampler2D plaster_scan : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform int surface_kind = 0;
uniform float evening : hint_range(0.0, 1.0) = 0.0;
varying vec3 world_point;
varying vec3 world_normal;
varying vec3 object_point;
varying vec3 object_normal;
varying vec3 instance_origin;
varying vec3 instance_size;
varying vec3 pane_across;
varying vec3 pane_up;

float noise_hash(vec2 v) {
	vec3 p = fract(v.xyx * vec3(.1031, .11369, .13787));
	p += dot(p, p.yzx + 19.19);
	return fract((p.x + p.y) * p.z);
}

float cell_edge(vec2 uv) {
	vec2 b = abs(fract(uv) - .5);
	return .5 - max(b.x, b.y);
}

float mottling(vec2 p) {
	vec2 cell = floor(p);
	vec2 t = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(mix(noise_hash(cell), noise_hash(cell + vec2(1, 0)), t.x),
		mix(noise_hash(cell + vec2(0, 1)), noise_hash(cell + vec2(1)), t.x), t.y);
}

vec3 relief_normal(vec3 point, vec3 normal, float relief) {
	vec3 step_x = dFdx(point);
	vec3 step_y = dFdy(point);
	vec3 across_x = cross(step_y, normal);
	vec3 across_y = cross(normal, step_x);
	float det = dot(step_x, across_x);
	vec3 slope = dFdx(relief) * across_x + dFdy(relief) * across_y;
	return normalize(max(abs(det), .000001) * normal - sign(det) * slope);
}

void vertex() {
	world_point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	object_point = VERTEX;
	object_normal = NORMAL;
	instance_origin = MODEL_MATRIX[3].xyz;
	instance_size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	pane_across = normalize(abs(NORMAL.z) >= abs(NORMAL.x) ? MODELVIEW_MATRIX[0].xyz : MODELVIEW_MATRIX[2].xyz);
	pane_up = normalize(MODELVIEW_MATRIX[1].xyz);
}

void fragment() {
	vec3 tint = COLOR.rgb;
	float horizontal = step(abs(world_normal.x), abs(world_normal.z));
	vec2 wall = vec2(mix(world_point.z, world_point.x, horizontal), world_point.y);
	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	if (surface_kind == 2 || surface_kind == 6) {
		bool tower = surface_kind == 6;
		float along_x = step(abs(object_normal.x), abs(object_normal.z));
		vec2 pane = vec2(mix(object_point.z, object_point.x, along_x), object_point.y) + .5;
		float width = mix(instance_size.z, instance_size.x, along_x);
		vec2 span = tower ? max(vec2(1.0), round(vec2(width / 1.57, instance_size.y / 3.3)))
			: vec2(max(1.0, ceil(width / 1.39)), 1.0);
		vec2 grid = pane * span;
		vec2 pixels = fwidth(grid);
		float footprint = max(pixels.x, pixels.y);
		vec2 margin = tower ? vec2(.045, .12) : vec2(.026);
		vec2 local = fract(grid);
		vec2 edge = min(local, 1.0 - local);
		vec2 blur = clamp(pixels * .56, vec2(.008), vec2(.20));
		vec2 trim = 1.0 - smoothstep(margin - blur, margin + blur, edge);
		float frame = max(max(trim.x, trim.y), step(.5, abs(object_normal.y)));
		float seed = noise_hash(floor(grid) + floor(instance_origin.xz * 8.3)
			+ vec2(instance_origin.y * 4.0, dot(object_normal, vec3(7.4, 0.0, 13.1))));
		float night = evening * smoothstep(tower ? .67 : .51, .89, seed);
		vec3 room = tint * (.36 + seed * .21);
		float fixture = 0.0;
		if (footprint < .18 && frame < .99) {
			vec2 opening = (local - margin) / (1.0 - 2.0 * margin);
			vec2 size = vec2(width, instance_size.y) / span * (1.0 - 2.0 * margin);
			vec3 ray = interior_ray(VIEW, pane_across, pane_up, facing);
			vec3 near_room = interior_room(opening, ray, vec3(size, tower ? 3.1 : 1.9),
				seed, 0.0, night, footprint, fixture);
			float detail = 1.0 - smoothstep(.09, .18, footprint);
			room = mix(room, near_room, detail);
			fixture *= detail;
		}
		vec3 reflected = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
		vec3 glazing = interior_glass(room, tint, reflected, facing, evening);
		ALBEDO = mix(glazing, tint * .33 + vec3(.055, .051, .043), frame);
		METALLIC = mix(.08, .63, frame);
		ROUGHNESS = mix((tower ? .20 : .15) + seed * .065, .37, frame);
		SPECULAR = mix(.57, .46, frame);
		EMISSION = (room * .82 + vec3(.70, .334, .101) * (fixture + .24)) * night * (1.0 - frame);
	} else if (surface_kind == 3 || surface_kind == 7) {
		float course = surface_kind == 7 ? object_point.y * instance_size.y / .183
			: object_point.x * instance_size.x / .66;
		float blur = fwidth(course);
		float bent_edge = abs(fract(course) - .5);
		float seam = (1.0 - smoothstep(.035, .065 + blur * .50, bent_edge))
			* (1.0 - smoothstep(.17, .56, blur));
		float shoulder = (1.0 - smoothstep(.070, .17 + blur * .33, bent_edge)) - seam;
		float wash = .90 + .14 * mottling(wall * vec2(.46, .19));
		float value = (1.0 + .12 * max(shoulder, 0.0) - .29 * seam) * wash;
		ALBEDO = tint * value;
		ROUGHNESS = .57 + .17 * seam;
		METALLIC = .37;
	} else if (surface_kind == 4) {
		float stripe_uv = object_point.x * instance_size.x / .58;
		float stripe_edge = abs(fract(stripe_uv) - .5);
		float blur = fwidth(stripe_uv);
		float stripe = 1.0 - smoothstep(.068, .10 + blur * .50, stripe_edge);
		stripe = mix(stripe, .18, smoothstep(.12, .50, blur));
		float dyed = .86 + .17 * mottling(vec2(stripe_uv * .53, object_point.z * 2.2));
		vec3 thread = mix(tint, vec3(.46, .41, .32), .57 * stripe);
		ALBEDO = thread * dyed;
		ROUGHNESS = .91;
	} else if (surface_kind == 5 || surface_kind == 8) {
		// 发光面板与普通幕墙附件共用批次，窄灯箱的两侧都有复古图案。
		float lit = surface_kind == 5 ? 1.0 : COLOR.a;
		ALBEDO = tint * mix(1.0, .78, lit);
		ROUGHNESS = mix(.85, .39, lit);
		EMISSION = tint * evening * lit * (1.40 + .22 * facing);
		if (lit > .5 && instance_size.y > 1.2 && instance_size.x < .25 && abs(object_normal.x) > .5) {
			vec2 panel = object_point.zy;
			float blur = clamp(max(fwidth(panel.x), fwidth(panel.y)), .004, .065);
			float rim = abs(max(abs(panel.x) * 1.09, abs(panel.y)) - .40);
			float pinstripe = 1.0 - smoothstep(.020, .020 + blur, rim);
			float enamel = interior_rect(panel, vec2(0.0), vec2(.425, .465), blur);
			float oval = 1.0 - smoothstep(.79, 1.0 + blur * 3.0,
				length((panel - vec2(0.0, .125)) * vec2(3.9, 6.7)));
			float type_bars = interior_rect(panel, vec2(0.0, -.140), vec2(.269, .030), blur)
				+ interior_rect(panel, vec2(0.0, -.243), vec2(.192, .019), blur);
			float paint = max(pinstripe * .90, max(oval, type_bars));
			ALBEDO = tint * (.20 + enamel * .23 + paint * .76);
			EMISSION = tint * evening * (.22 + paint * 2.05) * enamel;
		}
	} else {
		bool concrete = surface_kind == 1;
		vec2 slab = wall / (concrete ? vec2(1.50, .57) : vec2(.34, .125));
		slab.x += mod(floor(slab.y), 2.0) * .5;
		vec2 block = floor(slab);
		float block_seed = noise_hash(block);
		float chipping = mottling(wall * vec2(13.5, 17.0));
		float edge = cell_edge(slab) + (chipping - .5) * (concrete ? .016 : .033);
		float size_on_screen = max(fwidth(slab.x), fwidth(slab.y));
		float detail = 1.0 - smoothstep(.16, .58, size_on_screen);
		float mortar = (1.0 - smoothstep(.012, .042 + size_on_screen * .22, edge))
			* detail * (1.0 - abs(world_normal.y));
		float age = (block_seed - .5) * (concrete ? .037 : .18) * detail;
		vec2 scan_uv = wall * vec2(.65, .71) + instance_origin.xz * .043;
		vec3 mineral = texture(plaster_scan, scan_uv).rgb;
		float grit = dot(mineral, vec3(.2126, .7152, .0722));
		float grain = (chipping - .5) * (1.0 - smoothstep(.018, .078, max(fwidth(wall.x), fwidth(wall.y))));
		float mineral_flecks = mix(.87, 1.08, smoothstep(.24, .67, grit));
		float stains = mottling(wall * vec2(.32, .48));
		float runoff = smoothstep(.64, .87, mottling(wall * vec2(1.95, .17))) * smoothstep(.34, .72, stains);
		float staining = (.89 + .16 * stains) * (1.0 - runoff * .17);
		float skirt = (object_point.y + .5) * instance_size.y;
		float footing = mix(.57 + stains * .17, 1.0, smoothstep(.03, .81 + stains * .41, skirt));
		vec3 masonry = tint * (1.0 + age + grain * .12) * mineral_flecks * staining * footing;
		vec3 grout = mix(tint * .77, vec3(.201, .176, .143), concrete ? .14 : .44) * footing;
		vec3 color = mix(masonry, grout, mortar * (concrete ? .34 : .66));
		float roughness = clamp(.79 + grain * .15 + mortar * .10, .65, .96);
		apply_ride_weather(world_point, max(world_normal.y, 0.0), 0.10, color, roughness);
		ALBEDO = color;
		NORMAL = relief_normal(VERTEX, normalize(NORMAL),
			grain * .0029 + (grit - .5) * .0024 - mortar * (concrete ? .0015 : .0026));
		AO = max(.74, footing - mortar * .07);
		ROUGHNESS = roughness;
	}
}
