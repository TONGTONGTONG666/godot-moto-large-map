shader_type sky;

uniform sampler2D panorama : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D storm_panorama : source_color, filter_linear_mipmap, repeat_enable;
uniform float daylight = 1.0;
uniform float twilight = 0.0;
uniform float overcast = 0.0;
uniform vec3 sun_direction = vec3(-0.2, 0.5, 0.84);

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
	COLOR = color;
}
