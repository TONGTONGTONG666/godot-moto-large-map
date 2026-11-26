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
		color += vec3(1.0,.29,.095) * halation_strength * smoothstep(.70,.97,source)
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
			color += vec3(1.0,.78,.46) * (.135 * shafts * god_ray_strength)
				* (1.0 - smoothstep(.10,.74,radius));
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
	float vignette = smoothstep(.23, 1.85, dot(field,field));
	float grain = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(.06711056,.00583715))));
	color *= 1.0 - vignette * (.105 - .0525 * night_level);
	COLOR = vec4(color + (grain - .5) * .003, 1.0);
}
