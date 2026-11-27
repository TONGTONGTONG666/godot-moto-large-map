shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D scene : hint_screen_texture, repeat_disable, filter_linear;
uniform sampler3D day_lut : repeat_disable, filter_linear;
uniform sampler3D night_lut : repeat_disable, filter_linear;
uniform vec2 sun_uv = vec2(0.5);
uniform float grade_mix = 0.0;
uniform float night_level = 0.0;
uniform float god_ray_strength = 0.0;
uniform float anamorphic_strength = 0.0;
uniform float halation_strength = 0.0;
uniform vec3 halation_tint = vec3(1.0,.29,.095);
uniform float visor_rain = 0.0;
uniform float visor_wind = 0.0;
uniform float visor_crossflow = 0.0;
uniform vec3 visor_travel = vec3(0.0);
uniform float flare_strength = 0.0;
uniform float speed_blur = 0.0;
const vec3 LUMA = vec3(.2126, .7152, .0722);

vec3 sample_scene(vec2 uv) {
	return textureLod(scene, uv, 0.0).rgb;
}

vec3 streak_source(vec2 uv) {
	vec3 light = sample_scene(uv);
	float peak = max(light.r, max(light.g, light.b));
	float warm = smoothstep(.02, .33, light.r - light.b);
	return peak * smoothstep(.74, .97, peak) * mix(vec3(.30,.66,1.), vec3(1.,.61,.25), warm);
}

float riding_edge(vec2 field, float height) {
	return smoothstep(.68, 1.04, dot(field, field)) * (1.0 - smoothstep(.64, .76, height));
}

vec3 bead_hash(vec2 cell) {
	vec3 seed = fract(cell.xyx * vec3(.1031,.1030,.0973));
	seed += dot(seed, seed.yzx + 33.33);
	return fract((seed.xxy + seed.yzz) * seed.zyx);
}

vec3 visor_drops(vec3 color, vec2 uv, float aspect, float weight, bool mist) {
	float side = sign(uv.x - .5);
	vec2 scale = vec2(aspect, 1.0) * (mist ? 46.0 : 14.0);
	vec2 travel = vec2(visor_travel.x + side * visor_travel.z, visor_travel.y);
	vec2 grid = uv * scale - travel * (mist ? 2.0 : 1.0) + (mist ? 41.37 : 0.0);
	vec2 cell = mod(floor(grid), 128.0);
	vec3 seed = bead_hash(cell);
	vec3 scatter = bead_hash(cell + 53.7);
	float age = fract(visor_travel.y * ((6.0 + floor(scatter.y * 20.0)) / 128.0) + seed.z);
	float film = weight * smoothstep(.02,.17,age) * (1.0 - smoothstep(.71,.97,age));
	if (film < .002 || scatter.z < (mist ? .48 : .28)) {
		return color;
	}
	float run = age * age * (.22 + .18 * scatter.x);
	vec2 flow = normalize(vec2(side * 1.55 * visor_wind + visor_crossflow + (seed.y - .5) * .08,
		.27 + .28 * visor_wind));
	vec2 crossflow = vec2(flow.y, -flow.x);
	float radius = mist ? mix(.032,.105,scatter.x) : mix(.039,.118,scatter.x * scatter.x);
	float stretch = mist ? 1.0 : 1.22 + .85 * visor_wind + .23 * age;
	vec2 margin = radius * sqrt(crossflow * crossflow + flow * flow * stretch * stretch) + .12 * abs(flow);
	vec2 head = mix(margin, 1.0 - margin, seed.xy) + flow * ((run - .20) * .60);
	vec2 local = fract(grid) - head;
	float across = dot(local, crossflow);
	float along = dot(local, flow);
	vec2 sphere = vec2(across, along / stretch) / radius;
	float dist = dot(sphere, sphere);
	if (dist < 1.0) {
		float cap = sqrt(1.0 - dist);
		vec2 gradient = crossflow * sphere.x + flow * (sphere.y / stretch);
		vec3 glass = sample_scene(uv - gradient * radius / scale * (.40 + .46 * cap));
		float lower_rim = smoothstep(.32,.85,dist) * max(0.0, dot(gradient, vec2(-.30,.90)));
		vec3 sky_light = sample_scene(uv - vec2(0.0, 1.7 * radius / scale.y));
		return mix(color, glass + lower_rim * (.06 + .42 * sky_light),
			film * (1.0 - smoothstep(.64, 1.0, dist)));
	}
	if (!mist && along < 0.0) {
		vec2 room = mix(1.0 - head, head, step(vec2(0.0), flow)) / max(abs(flow), vec2(.001));
		float length_left = min(min(room.x, room.y) - .018, run + .12 + .25 * visor_wind);
		float tail = -along / max(.01, length_left);
		float width = radius * .49 * (1.0 - smoothstep(.0, 1.0, tail));
		across += .012 * sin(tail * 6.0 + seed.x * TAU) * tail;
		if (tail < 1.0 && abs(across) < width) {
			float ridge = across / max(.0001, width);
			vec3 wet = sample_scene(uv - crossflow * ridge * width / scale);
			color = mix(color, wet, film * .44 * (1.0 - tail) * (1.0 - ridge * ridge));
		}
	}
	return color;
}

float hex_bokeh(vec2 offset, float radius) {
	vec2 point = abs(offset) / radius;
	float facet = max(point.y, dot(point, vec2(.8660254, .5)));
	return (1.0 - smoothstep(.69, 1.0, facet)) * (.23 + .53 * smoothstep(.46, .81, facet));
}

vec3 lens_ghosts(vec2 uv, float aspect) {
	vec2 metric = vec2(aspect, 1.0);
	vec2 point = (uv - .5) * metric;
	vec2 axis = (sun_uv - .5) * metric;
	float axis_sq = dot(axis, axis);
	vec2 nearest = axis * clamp(dot(point, axis) / max(.0001, axis_sq), -.93, .64);
	if (dot(point - nearest, point - nearest) > .009) {
		return vec3(0.0);
	}
	float ring = length(point - .64 * axis);
	float halo = 1.0 - smoothstep(.003, .019, abs(ring - .054));
	float prism = length(point + .93 * axis);
	vec3 dispersion = 1.0 - smoothstep(vec3(.002), vec3(.012), abs(vec3(prism) - vec3(.081,.076,.071)));
	return vec3(1.0,.64,.29) * (.32 * halo + hex_bokeh(point - .29 * axis, .025))
		+ vec3(.42,.72,.83) * hex_bokeh(point + .24 * axis, .039)
		+ vec3(.93,.50,.29) * hex_bokeh(point + .59 * axis, .018) + .20 * dispersion;
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 px = SCREEN_PIXEL_SIZE;
	vec2 field = abs(2.0 * uv - 1.0);
	float edge = max(field.x, field.y);
	vec3 color = sample_scene(uv);
	vec3 left = sample_scene(uv - vec2(px.x, 0.0));
	vec3 right = sample_scene(uv + vec2(px.x, 0.0));
	vec3 top = sample_scene(uv - vec2(0.0, px.y));
	vec3 bottom = sample_scene(uv + vec2(0.0, px.y));
	vec3 detail = color - .25 * (left + right + top + bottom);
	color += clamp(detail, vec3(-.08), vec3(.08)) * (.18 - .12 * edge);
	if (edge > .95) {
		float fringe = .21 * smoothstep(.95, 1.0, edge);
		vec2 across = uv.x > .5 ? vec2(right.r, left.b) : vec2(left.r, right.b);
		vec2 along = uv.y > .5 ? vec2(bottom.r, top.b) : vec2(top.r, bottom.b);
		color.rb = mix(color.rb, mix(across, along, field.y / (field.x + field.y)), fringe);
	}
	if (speed_blur > .001) {
		float weight = riding_edge(field, uv.y);
		if (weight > .001) {
			vec2 stride = (uv - .5) * (.010 * speed_blur * weight);
			vec3 trail = color;
			for (int tap = 1; tap <= 3; tap++) {
				trail += sample_scene(uv + stride * float(tap));
			}
			color = mix(color, trail * .25, weight * speed_blur);
		}
	}
	if (visor_rain > .001) {
		float weight = riding_edge(field, uv.y) * visor_rain * smoothstep(.12,.33,field.x);
		if (weight > .001) {
			color = visor_drops(color, uv, px.y / px.x, weight, false);
			color = visor_drops(color, uv, px.y / px.x, weight * .66, true);
		}
	}
	// 半个体素偏移可使黑白端点与程序化格点严格对齐。
	vec3 coord = clamp(color, vec3(0.0), vec3(1.0)) * (16.0 / 17.0) + (.5 / 17.0);
	if (grade_mix >= 1.0) {
		color = texture(night_lut, coord).rgb;
	} else {
		color = texture(day_lut, coord).rgb;
		if (grade_mix > 0.0) {
			color = mix(color, texture(night_lut, coord).rgb, grade_mix);
		}
	}
	if (halation_strength > .001) {
		vec3 rim = max(max(left, right), max(top, bottom));
		float source = max(dot(rim, LUMA), rim.r * .87);
		color += halation_tint * halation_strength * smoothstep(.70,.97,source)
			* max(0.0, source - dot(color,LUMA));
	}
	if (god_ray_strength > .001) {
		vec2 radial = sun_uv - uv;
		float radius = length(radial * vec2(px.y / px.x, 1.0));
		if (radius < .74) {
			float shafts = 0.0;
			vec2 stride = radial * .065;
			vec2 at = uv + stride * .5;
			for (int tap = 0; tap < 10; tap++) {
				shafts += smoothstep(.68,.94,dot(sample_scene(at), LUMA)) * (1.0 - .055 * float(tap));
				at += stride;
			}
			color += vec3(1.0,.84,.62) * (.135 * shafts * god_ray_strength)
				* (1.0 - smoothstep(.10,.74,radius)) * (1.0 - .65 * smoothstep(.60,1.0,dot(color,LUMA)));
		}
	}
	if (anamorphic_strength > .001) {
		vec3 streak = vec3(0.0);
		for (int tap = 1; tap <= 4; tap++) {
			float step_id = float(tap);
			vec2 offset = vec2(px.x * step_id * (step_id + .6), 0.0);
			streak += (streak_source(uv - offset) + streak_source(uv + offset)) * (1.0 - .17 * step_id);
		}
		color += streak * (.20 * anamorphic_strength);
	}
	if (flare_strength > .001) {
		color += flare_strength * lens_ghosts(uv, px.y / px.x);
	}
	float vignette = smoothstep(.23, 1.85, dot(field,field));
	float grain = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(.06711056,.00583715))));
	color *= 1.0 - vignette * (.105 - .0525 * night_level);
	COLOR = vec4(color + (grain - .5) * .003, 1.0);
}
