shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://assets/weather/surface.gdshaderinc"

uniform sampler2D plaster_scan : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform int surface_kind = 0;
uniform float evening : hint_range(0.0, 1.0) = 0.0;
varying vec3 world_point;
varying vec3 world_normal;
varying vec3 object_point;
varying vec3 object_normal;
varying vec3 instance_origin;
varying vec3 instance_size;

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
}

void fragment() {
	vec3 tint = COLOR.rgb;
	float horizontal = step(abs(world_normal.x), abs(world_normal.z));
	vec2 wall = vec2(mix(world_point.z, world_point.x, horizontal), world_point.y);
	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	if (surface_kind == 2) {
		// 用同一层玻璃绘制窗框、后退的百叶和反射天光。
		float along_x = step(abs(object_normal.x), abs(object_normal.z));
		vec2 pane = vec2(mix(object_point.z, object_point.x, along_x), object_point.y) + .5;
		float width = mix(instance_size.z, instance_size.x, along_x);
		float divisions = max(1.0, ceil(width / 1.39));
		vec2 frame_grid = vec2(pane.x * divisions, pane.y);
		float edge = cell_edge(frame_grid);
		float edge_blur = clamp(max(fwidth(frame_grid.x), fwidth(frame_grid.y)) * .48, .007, .14);
		float frame = 1.0 - smoothstep(.022, .022 + edge_blur, edge);
		float stripe = noise_hash(floor(instance_origin.xz * 8.3) + vec2(instance_origin.y * 4.0, floor(frame_grid.x)));
		float grazing = 1.0 - facing;
		grazing *= grazing;
		vec3 reflected = reflect(-VIEW, NORMAL);
		float sky = .59 + .41 * smoothstep(-.2, .62, (mat3(INV_VIEW_MATRIX) * reflected).y);
		float inside = 1.0 - smoothstep(.034, .21, edge);
		float shade_edge = .58 + (stripe - .5) * .58;
		float shade = smoothstep(shade_edge - .009, shade_edge + edge_blur, pane.y);
		float slat_y = pane.y - VIEW.y * .035;
		float slats = .80 + .20 * (1.0 - abs(fract(slat_y * 10.0) * 2.0 - 1.0))
			* (1.0 - smoothstep(.018, .065, fwidth(slat_y)));
		vec3 cloth = mix(vec3(.085, .073, .059), vec3(.201, .174, .137), stripe) * slats;
		float lit_shade = shade * mix(.36, .90, stripe);
		vec3 room = mix(tint * (.23 + pane.y * .42) + vec3(.024, .016, .010), cloth, lit_shade)
			* (1.0 - .48 * inside);
		vec3 glass = mix(room, tint * .37 + vec3(.092, .126, .157) * sky,
			(grazing * .60 + .17) * mix(1.0, .46, evening));
		vec3 metal = tint * .28 + vec3(.062, .058, .048);
		ALBEDO = mix(glass, metal, frame);
		METALLIC = mix(.21, .25, frame);
		ROUGHNESS = mix(.15 + stripe * .10, .55, frame);
		EMISSION = vec3(.005, .010, .021) * sky * grazing * (1.0 - frame);
		vec3 room_light = mix(vec3(.52, .25, .083), vec3(.41, .28, .15), stripe);
		EMISSION += room_light * evening * smoothstep(.59, .89, stripe)
			* (1.0 - shade * (.37 + slats * .14)) * (1.0 - frame) * (1.0 - .45 * inside);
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
	} else if (surface_kind == 5) {
		ALBEDO = tint * .78;
		ROUGHNESS = .39;
		EMISSION = tint * evening * (1.40 + .22 * facing);
	} else if (surface_kind == 6) {
		float along_x = step(abs(object_normal.x), abs(object_normal.z));
		float width = mix(instance_size.z, instance_size.x, along_x);
		vec2 panel = vec2(mix(object_point.z, object_point.x, along_x), object_point.y) + .5;
		vec2 span = vec2(max(1.0, round(width / 1.57)), max(1.0, round(instance_size.y / 3.3)));
		vec2 grid = panel * span;
		vec2 line = abs(fract(grid) - .5);
		vec2 blur = clamp(fwidth(grid) * .48, vec2(.008), vec2(.20));
		float jamb = smoothstep(.435 - blur.x, .465 + blur.x, line.x);
		float spandrel = smoothstep(.364 - blur.y, .419 + blur.y, line.y);
		float trim = max(jamb, spandrel);
		float tenant = noise_hash(floor(grid) + floor(instance_origin.xz * 3.0));
		float sky_y = (mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL)).y;
		vec3 glazing = tint * (.62 + .29 * tenant) + vec3(.053, .077, .094)
			* smoothstep(-.2, .56, sky_y) * (1.12 - .76 * facing);
		ALBEDO = mix(glazing, tint * .43 + vec3(.034, .039, .035), trim);
		ROUGHNESS = mix(.28, .65, trim);
		METALLIC = .26;
		EMISSION = vec3(.27, .15, .069) * evening * smoothstep(.73, .98, tenant) * (1.0 - trim);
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
