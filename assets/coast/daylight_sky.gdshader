shader_type sky;

uniform sampler2D panorama : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D storm_panorama : source_color, filter_linear_mipmap, repeat_enable;
uniform float daylight = 1.0;
uniform float twilight = 0.0;
uniform float overcast = 0.0;
uniform vec3 sun_direction = vec3(-0.2, 0.5, 0.84);
uniform float aurora_strength : hint_range(0.0, 1.5) = 0.0;
uniform float aurora_phase = 0.0;
uniform float rainbow_strength : hint_range(0.0, 1.0) = 0.0;

vec3 curtain(float azimuth, float altitude, float phase, float base) {
	float fold = sin(azimuth * 3.0 + phase);
	float height = altitude - (base + 0.09 * fold + 0.035 * sin(azimuth * 9.0 - phase));
	float veil = smoothstep(-0.025, 0.018, height) * (1.0 - smoothstep(0.02, 0.32, height));
	float fibers = 0.66 + 0.34 * sin(azimuth * 68.0 + 5.0 * fold + 1.8 * height);
	vec3 hue = mix(vec3(0.08, 0.91, 0.39), vec3(0.12, 0.73, 0.86), smoothstep(0.0, 0.10, height));
	hue = mix(hue, vec3(0.64, 0.26, 0.91), smoothstep(0.10, 0.23, height));
	return hue * (veil * fibers * fibers);
}

vec3 night_sky(vec3 ray) {
	float azimuth = dot(ray.xz, vec2(0.86, -0.51));
	vec3 ribbons = curtain(azimuth, ray.y, aurora_phase, 0.23);
	ribbons += 0.46 * curtain(dot(ray.xz, vec2(0.62, 0.78)), ray.y, -aurora_phase, 0.45);
	float band = 1.0 - smoothstep(0.0, 0.20, abs(dot(ray, vec3(0.65, 0.48, -0.59))));
	vec2 grid = ray.xz * (318.0 / (1.0 + ray.y));
	vec3 seed = fract(floor(grid).xyx * vec3(0.1031, 0.1030, 0.0973));
	seed += dot(seed, seed.yzx + 33.33);
	vec3 random = fract((seed.xxy + seed.yzz) * seed.zyx);
	vec2 offset = fract(grid) - (0.25 + random.xy * 0.50);
	float stars = (1.0 - smoothstep(0.001, 0.047, dot(offset, offset)))
		* smoothstep(0.90 - band * 0.12, 1.0, random.z);
	return ribbons * 0.58 + vec3(0.69, 0.80, 1.0) * (stars * 1.4 + band * band * (0.022 + 0.022 * random.x));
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
		opacity = 0.085;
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
	if (aurora_strength > 0.0 && night_vis > 0.001 && EYEDIR.y > 0.04) {
		color += night_sky(EYEDIR) * (aurora_strength * night_vis * smoothstep(0.04, 0.17, altitude));
	}
	if (rainbow_strength > 0.0 && EYEDIR.y > 0.0) {
		float cloud_light = dot(clouds, vec3(0.2126, 0.7152, 0.0722));
		color += rainbow_arc(dot(EYEDIR, -sun_direction)) * rainbow_strength
			* smoothstep(0.0, 0.085, altitude) * mix(0.38, 1.0, smoothstep(0.09, 0.85, cloud_light));
	}
	COLOR = color;
}
