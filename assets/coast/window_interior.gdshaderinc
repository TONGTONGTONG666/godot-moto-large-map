vec3 interior_ray(vec3 view, vec3 across, vec3 up, float facing) {
	return vec3(-dot(view, across), -dot(view, up), max(facing, .0001));
}

float interior_rect(vec2 point, vec2 center, vec2 extent, float blur) {
	vec2 edge = abs(point - center) - extent;
	return 1.0 - smoothstep(-blur, blur, max(edge.x, edge.y));
}

vec3 interior_room(vec2 opening, vec3 ray, vec3 size, float seed, float retail,
		float night, float footprint, out float fixture) {
	// 从玻璃射入，取左右墙、上下表面和后墙中最先命中的平面。
	vec3 origin = vec3(clamp(opening, vec2(.001), vec2(.999)) * size.xy, 0.0);
	vec3 boundary = mix(vec3(0.0), size, step(vec3(0.0), ray));
	vec3 distances = abs(boundary - origin) / max(abs(ray), vec3(.0001));
	float distance_to_wall = min(distances.z, min(distances.x, distances.y));
	vec3 hit = clamp((origin + ray * distance_to_wall) / size, vec3(0.0), vec3(1.0));
	float side = step(distances.x, min(distances.y, distances.z));
	float horizontal = (1.0 - side) * step(distances.y, distances.z);
	float ceiling = horizontal * step(0.0, ray.y);
	float floor_mask = horizontal - ceiling;
	float back = 1.0 - side - horizontal;
	float blur = clamp(footprint * .75, .008, .075);
	float detail = 1.0 - smoothstep(.035, .14, footprint);

	vec3 plaster = mix(vec3(.22, .173, .131), vec3(.36, .309, .233), seed);
	vec3 wood = mix(vec3(.048, .032, .021), vec3(.13, .082, .049), seed);
	vec2 lamp_offset = (hit.xz - vec2(.50, .46)) * vec2(size.x, size.z);
	float lamp_distance = dot(lamp_offset, lamp_offset);
	float pool = 1.0 / (1.0 + lamp_distance * 2.0);
	float seam = smoothstep(.035, .17, min(hit.y, 1.0 - hit.y));
	vec3 room = plaster * (back * (.65 + seam * .25) + side * (.68 - hit.z * .23));
	room += ceiling * plaster * (.74 + pool * .34);
	room += floor_mask * (wood * (1.12 - hit.z * .43) + plaster * (night * pool * .36));
	room += plaster * night * (.14 + ceiling * pool * .27);
	fixture = ceiling * (pool * .26 + (1.0 - smoothstep(.018, .044, lamp_distance)) * .95);

	// 陈设与墙面共用命中坐标，窄窗侧墙也保留布帘与踢脚线。
	vec2 wall_uv = vec2(mix(hit.x, hit.z, side), hit.y);
	float curtain = interior_rect(wall_uv, vec2(.13, .59), vec2(.13, .41), blur);
	curtain *= .66 + .29 * abs(fract(wall_uv.x * 22.0) * 2.0 - 1.0) * detail;
	float picture = interior_rect(wall_uv, vec2(.69, .65), vec2(.14, .13), blur);
	float print_mask = interior_rect(wall_uv, vec2(.69, .65), vec2(.111, .102), blur);
	float cabinet = interior_rect(wall_uv, vec2(.63, .20), vec2(.29, .21), blur);
	vec2 shelf_uv = wall_uv * vec2(mix(14.0, 19.0, retail), mix(5.0, 5.8, retail));
	shelf_uv.x += floor(shelf_uv.y) * .38;
	float stock_seed = fract(dot(floor(shelf_uv), vec2(.374, .619)) + seed * 9.32);
	vec2 cell = fract(shelf_uv);
	float shelf = 1.0 - smoothstep(.07, .16 + blur, cell.y);
	float stock = interior_rect(cell, vec2(.47, .28), vec2(.24 + stock_seed * .13, .25), .05);
	float shelving = mix(interior_rect(wall_uv, vec2(.76, .33), vec2(.20, .27), blur)
		* step(.58, seed), interior_rect(wall_uv, vec2(.54, .36), vec2(.46, .32), blur), retail);
	float furnishings = max(curtain * (1.0 - retail), max(picture, cabinet) * back * (1.0 - retail));
	room = mix(room, wood + plaster * .29 * print_mask, furnishings * (back + side) * detail);
	room = mix(room, wood * (1.18 + shelf * .75 + stock * stock_seed * 1.45),
		shelving * (back + side * .75) * detail);

	if (retail > .5) {
		// 展示台位于货架之前，吊灯悬在房间中段，各自独立遮挡后墙。
		float counter_at = size.z * .37 / max(ray.z, .0001);
		vec2 counter_uv = (origin.xy + ray.xy * counter_at) / size.xy;
		float counter = interior_rect(counter_uv, vec2(.39 + seed * .16, .19), vec2(.30, .14), blur)
			* step(counter_at, distance_to_wall) * detail;
		float top = smoothstep(.285, .325, counter_uv.y);
		room = mix(room, wood * (1.06 + top * 1.06), counter);
		float lamp_at = size.z * .46 / max(ray.z, .0001);
		vec2 lamp_uv = (origin.xy + ray.xy * lamp_at) / size.xy;
		float lamp_visible = step(lamp_at, distance_to_wall) * detail;
		float shade = interior_rect(lamp_uv, vec2(.50, .81), vec2(.11, .035), blur) * lamp_visible;
		float cord = interior_rect(lamp_uv, vec2(.50, .92), vec2(.012, .085), blur) * lamp_visible;
		room = mix(room, mix(wood, vec3(.36, .215, .079), shade), max(shade, cord));
		fixture += shade * .83;
	}
	return room;
}

vec3 interior_glass(vec3 room, vec3 tint, vec3 ray_reflected, float facing, float night) {
	float grazing = 1.0 - facing;
	float fresnel = grazing * grazing;
	fresnel *= fresnel * grazing;
	vec3 sky_tint = mix(vec3(.052, .071, .081), vec3(.17, .242, .29),
		smoothstep(-.18, .56, ray_reflected.y));
	return mix(room * (.61 + tint * .40), sky_tint + tint * .17,
		(.17 + .68 * fresnel) * mix(1.0, .62, night));
}
