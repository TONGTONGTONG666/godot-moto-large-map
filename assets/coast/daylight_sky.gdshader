shader_type sky;

uniform sampler2D panorama : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D storm_panorama : source_color, filter_linear_mipmap, repeat_enable;
uniform float daylight = 1.0;
uniform float twilight = 0.0;
uniform float overcast = 0.0;
uniform float monterey_clear_air : hint_range(0.0, 1.0) = 0.0;
uniform vec3 sun_direction = vec3(-0.2, 0.5, 0.84);
uniform float aurora_strength : hint_range(0.0, 1.5) = 0.0;
uniform float aurora_boost : hint_range(0.0, 1.5) = 0.0;
uniform float aurora_phase = 0.0;
uniform float rainbow_strength : hint_range(0.0, 1.0) = 0.0;

vec3 sky_hash(vec2 cell) {
	vec3 seed = fract(cell.xyx * vec3(.1031, .1030, .0973));
	seed += dot(seed, seed.yzx + 33.33);
	return fract((seed.xxy + seed.yzz) * seed.zyx);
}

float cloud_noise(vec2 point) {
	vec2 cell = floor(point);
	vec2 blend = smoothstep(vec2(0.0), vec2(1.0), fract(point));
	return mix(mix(sky_hash(cell).x, sky_hash(cell + vec2(1, 0)).x, blend.x),
		mix(sky_hash(cell + vec2(0, 1)).x, sky_hash(cell + vec2(1)).x, blend.x), blend.y);
}

float cloud_fbm(vec2 point) {
	return .66 * cloud_noise(point) + .34 * cloud_noise(vec2(point.y, -point.x) * 2.16 + 9.4);
}

vec3 aurora_silk(vec3 ray) {
	vec2 p = ray.xz / (ray.y + 0.14);
	p = vec2(dot(p, vec2(.80, .60)), dot(p, vec2(-.60, .80)));
	vec2 drift = .23 * vec2(cos(aurora_phase), sin(aurora_phase));
	float warp = cloud_fbm(p * .68 + drift) - .5;
	vec3 silk = vec3(0.0);
	for (int layer = 0; layer < 5; layer++) {
		float height = float(layer) * .25;
		vec2 plane = p * (1.0 + .34 * height);
		float course = plane.x + .85 * warp + drift.x;
		float axis = 1.12 * sin(course * 1.32) + .38 * sin(course * 2.13 + .57) + 1.25 * warp;
		float distance_to_sheet = min(abs(plane.y - axis - 1.32), abs(plane.y - .73 * axis + 2.18) * 1.32);
		float width = .095 + .25 * height;
		if (distance_to_sheet >= width) {
			continue;
		}
		float ribbon = 1.0 - smoothstep(.018, width, distance_to_sheet);
		float fiber = cloud_noise(vec2(course * 14.0 + 3.0 * warp, plane.y * .95 + drift.y));
		vec3 tint = mix(vec3(.055, 1.02, .42), vec3(.075, .78, .73), smoothstep(0.0, .33, height));
		tint = mix(tint, mix(vec3(.54, .19, .87), vec3(.93, .34, .63), fiber), smoothstep(.27, .85, height));
		silk += tint * ribbon * (.28 + .72 * fiber) * mix(.56, .10, height);
	}
	return silk;
}

vec3 night_sky(vec3 ray) {
	vec2 dome = ray.xz / (1.0 + ray.y);
	float dust = cloud_fbm(dome * 11.0);
	float band = 1.0 - smoothstep(.012, .22, abs(dot(ray, vec3(.65, .48, -.59)) + .11 * (dust - .5)));
	vec2 grid = dome * 318.0;
	vec3 random = sky_hash(floor(grid));
	vec2 offset = fract(grid) - (0.25 + random.xy * 0.50);
	float radius = mix(.095, .23, random.y * random.y);
	float stars = (1.0 - smoothstep(.001, radius * radius, dot(offset, offset)))
		* smoothstep(0.90 - band * 0.12, 1.0, random.z);
	vec3 star = mix(vec3(.64, .78, 1.0), vec3(1.0), smoothstep(.08, .50, random.x));
	star = mix(star, vec3(1.0, .84, .61), smoothstep(.67, .96, random.x));
	return aurora_silk(ray) + star * stars * (.55 + random.z * random.z)
		+ mix(vec3(.045,.059,.10), vec3(.12,.095,.13), dust) * band * band * smoothstep(.22,.78,dust);
}

vec3 rainbow_arc(float cosine) {
	// 用反太阳夹角的余弦定位弧带，副虹的色序相反。
	float spectral;
	float opacity;
	if (cosine > 0.73135 && cosine < 0.76604) {
		spectral = (0.76604 - cosine) / 0.03469;
		opacity = 0.52;
	} else if (cosine > 0.60182 && cosine < 0.64279) {
		spectral = (cosine - 0.60182) / 0.04097;
		opacity = 0.095;
	} else {
		return vec3(0.0);
	}
	vec3 lobes = (spectral - vec3(0.83, 0.50, 0.23)) * vec3(2.7, 3.8, 3.6);
	vec3 spectrum = max(vec3(0.0), 1.0 - lobes * lobes);
	spectrum.r += 0.36 * (1.0 - smoothstep(0.03, 0.22, spectral));
	return spectrum * opacity * smoothstep(0.0, 0.15, spectral) * (1.0 - smoothstep(0.85, 1.0, spectral));
}

void sky() {
	vec3 clouds = texture(panorama, SKY_COORDS).rgb;
	float altitude = max(0.0, EYEDIR.y);
	float near_horizon = exp(-altitude * 5.7);
	float sun_facing = pow(max(0.0, dot(EYEDIR, sun_direction)), 3.3);
	vec3 night = mix(vec3(.15, .32, .46), vec3(.36, .54, .64), near_horizon);
	vec3 blue_hour = vec3(0.32, 0.48, 0.72) * (0.55 + 0.45 * near_horizon);
	vec3 sea_sky = mix(vec3(.88, .95, 1.05), vec3(1.0), near_horizon);
	vec3 tint = mix(night, sea_sky, daylight);
	vec3 sunset = mix(vec3(.66, .38, .21), vec3(1.12, .56, .22), sun_facing);
	vec3 color = clouds * tint * mix(.24, .68, daylight);
	color += (blue_hour * .08 + sunset * (.18 + sun_facing * .68) * near_horizon) * twilight;
	if (monterey_clear_air > 0.0) {
		// 保留 HDRI 云层亮度，在晴空叠加海岸地平线的散射渐变。
		float depth = 1.0 - exp(-altitude * 5.5);
		vec3 air = mix(vec3(.42, .65, .88), vec3(.075, .25, .60), depth);
		float cloud_light = dot(clouds, vec3(.2126, .7152, .0722));
		air *= 0.77 + clamp(cloud_light, 0.0, 1.7) * 0.19;
		color = mix(color, air, monterey_clear_air * (1.0 - overcast) * smoothstep(0.0, .13, EYEDIR.y + .05));
	}
	if (daylight > .18 && overcast < .98 && altitude > .025) {
		vec3 solar = LIGHT0_ENABLED ? LIGHT0_DIRECTION : sun_direction;
		float facing = max(0.0, dot(EYEDIR, solar));
		vec2 plane = EYEDIR.xz / (altitude + .19);
		vec2 wind = plane + solar.xz * 1.8;
		float bend = cloud_noise(wind * .74);
		float cirrus = smoothstep(.53, .84, cloud_fbm(vec2(wind.x * 1.3, wind.y * 9.0 + bend * 3.4)));
		float rim = 0.0;
		if (facing > .70) {
			vec3 tangent = solar - EYEDIR * facing;
			float radial = max(.12, length(EYEDIR.xz));
			vec2 delta = vec2(dot(vec2(EYEDIR.z, -EYEDIR.x), tangent.xz) / (TAU * radial * radial),
				-tangent.y / (PI * radial));
			vec3 lit = texture(panorama, SKY_COORDS + .025 * delta).rgb;
			rim = clamp(dot(clouds - lit, vec3(.2126,.7152,.0722)), 0.0, 1.8) * smoothstep(.70, .97, facing);
		}
		color += (cirrus * vec3(.080,.086,.095) + rim * vec3(.72,.68,.60))
			* daylight * (1.0 - overcast) * smoothstep(.025,.16,altitude);
	}
	if (overcast > 0.0) {
		// The visible clouds and the cubemap reflections share the HDR panorama.
		vec2 storm_uv = vec2(fract(SKY_COORDS.x + 0.196), SKY_COORDS.y);
		vec3 cloud = texture(storm_panorama, storm_uv).rgb * 0.27;
		vec3 luma = vec3(.2126, .7152, .0722);
		float luminance = dot(cloud, luma);
		// Sample cloud folds above the horizon separately from the broad HDR lighting.
		vec2 upper_uv = vec2(fract(storm_uv.x + .37), mix(storm_uv.y, .19, .52));
		float folds = dot(texture(storm_panorama, upper_uv).rgb, luma) * .27;
		float relief = clamp((folds - .37) * .64, -.18, .20);
		float shoulder = 1.0 + max(0.0, luminance - .51) * .55;
		vec3 grey = mix(vec3(luminance), cloud, .49) / shoulder;
		grey *= (1.0 + relief * (1.0 - near_horizon * .31))
			* mix(vec3(.76, .86, .98), vec3(.95, .98, 1.0), near_horizon);
		grey += near_horizon * vec3(.024, .034, .045);
		vec3 storm = grey * mix(vec3(.12, .25, .33), vec3(1.0), daylight);
		storm += sunset * (.04 * twilight * near_horizon);
		color = mix(color, storm, overcast);
	}
	float night_vis = 1.0 - smoothstep(0.18, 0.58, daylight);
	float aurora = max(aurora_strength, aurora_boost);
	if (aurora > 0.0 && night_vis > 0.001 && EYEDIR.y > 0.04) {
		color += night_sky(EYEDIR) * (aurora * night_vis * smoothstep(0.04, 0.17, altitude));
	}
	if (rainbow_strength > 0.0 && EYEDIR.y > 0.0) {
		float cloud_light = dot(clouds, vec3(0.2126, 0.7152, 0.0722));
		color += rainbow_arc(dot(EYEDIR, -sun_direction)) * rainbow_strength
			* smoothstep(0.0, 0.085, altitude) * mix(0.38, 1.0, smoothstep(0.09, 0.85, cloud_light));
	}
	COLOR = color;
}
