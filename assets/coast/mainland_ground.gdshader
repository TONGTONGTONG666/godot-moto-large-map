shader_type spatial;

#include "res://assets/coast/harbor_ground.gdshaderinc"
#include "res://assets/weather/ground_finish.gdshaderinc"
#include "res://assets/coast/redbay_sand.gdshaderinc"

uniform sampler2D scrub : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D stone : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D harbor_rock : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D scrub_normal_map : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D stone_normal_map : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec2 dune_center;
uniform vec2 quarry_center;
uniform float coast_sunlight = 1.0;

varying vec3 ground_position;
varying vec3 ground_normal;

vec2 rock_cut_gradient(vec2 point, float footprint, float tilt) {
	// 真正的坡度来自起伏函数的解析梯度，随像素覆盖范围滤除高频裂隙。
	vec2 bedding_axis = vec2(tilt, 1.0) * 6.9;
	vec2 joint_axis = vec2(1.0, -.64) * 9.6;
	float bedding = dot(point, bedding_axis);
	float joint = dot(point, joint_axis);
	vec2 wave = sin(vec2(bedding, joint));
	vec2 crease = cos(vec2(bedding, joint)) * .5 + .5;
	vec2 fade = 1.0 - smoothstep(vec2(.16, .10), vec2(.62, .42), vec2(footprint));
	fade *= wave * crease * crease;
	return bedding_axis * (fade.x * .052) + joint_axis * (fade.y * .027);
}

void vertex() {
	ground_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	ground_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 p = ground_position;
	vec3 n = normalize(ground_normal);
	float distance_to_eye = distance(p, CAMERA_POSITION_WORLD);
	float footprint = ride_ground_footprint(p.xz);
	float patch = ride_ground_noise(p.xz * 0.37, footprint * 0.37);
	float grit = ride_ground_noise(p.xz * 4.8, footprint * 4.8);
	vec2 uv = p.xz * 0.19;
	vec3 grass = texture(scrub, uv).rgb;
	vec3 weights = pow(abs(n), vec3(4.0));
	weights /= max(dot(weights, vec3(1.0)), 0.001);
	vec3 rock = texture(stone, p.zy * 0.14).rgb * weights.x
		+ texture(stone, p.xz * 0.14).rgb * weights.y
		+ texture(stone, p.xy * 0.14).rgb * weights.z;
	float inland_rock = smoothstep(5030.0, 5290.0, p.x);
	float steep_face = (1.0 - smoothstep(0.63, 0.95, n.y)) * inland_rock;
	if (steep_face > 0.001) {
		// 斜向投影打散大面积断崖上的纵向重复。
		vec2 face = vec2(p.z * 0.62 + p.x * 0.78, p.y + p.z * 0.16 - p.x * 0.13);
		float beds = ride_world_field(face * vec2(0.052, 0.096) + vec2(19.0, 45.0));
		float talus = ride_world_field(p.xz * 0.038 + vec2(8.0, 94.0));
		vec3 blocks = texture(harbor_rock, face * vec2(0.118, 0.083)).rgb;
		vec3 joints = texture(harbor_rock, face.yx * 0.041 + vec2(0.67, 0.32)).rgb;
		vec3 cut = mix(blocks, joints, 0.42 + talus * 0.23);
		cut *= mix(vec3(0.65, 0.72, 0.70), vec3(1.09, 1.01, 0.91), beds);
		rock = mix(rock, cut, steep_face * 0.89);
	}
	// 远处用整片林地和岩层色带表现山体，减弱近景纹理的重复。
	float distant = smoothstep(50.0, 245.0, distance_to_eye);
	if (distant > 0.0) {
		vec2 along_ridge = mat2(vec2(0.83, 0.56), vec2(-0.56, 0.83)) * p.xz;
		float watershed = ride_world_field(along_ridge * vec2(0.016, 0.027) + vec2(19.0, 7.0));
		float clusters = ride_world_field(p.xz * 0.075 + vec2(28.0, 114.0));
		float stands = smoothstep(0.30, 0.74, watershed * 0.72 + clusters * 0.28);
		float strata = ride_world_field(vec2(along_ridge.x * 0.024, p.y * 0.12 + watershed)
			+ vec2(66.0, 35.0));
		vec3 forest = mix(vec3(0.045, 0.070, 0.036), vec3(0.132, 0.159, 0.086), stands);
		vec3 bedrock = mix(vec3(0.121, 0.113, 0.089), vec3(0.249, 0.221, 0.154), strata);
		grass = mix(grass, forest, distant * 0.96);
		rock = mix(rock, bedrock * (0.90 + clusters * 0.20), distant * 0.96);
	}
	float cover = smoothstep(0.76, 0.96, n.y + (patch - 0.5) * 0.17);
	float strand = 1.0 - smoothstep(3.0, 9.0, p.y);
	float broad = sin(p.x * 0.024 + p.z * 0.016) * cos(p.z * 0.021);
	vec3 vegetation = grass * ride_scrub_tint(p.xz);
	vec3 mainland = mix(mix(rock, vegetation, cover), rock * vec3(1.0, 0.9, 0.72), strand * 0.86);
	float dune = 1.0 - smoothstep(0.37, 1.0, length((p.xz - dune_center) / vec2(106.0, 42.0)));
	float sand_cover = dune * smoothstep(0.48, 0.91, n.y);
	vec3 sand = vec3(0.57, 0.43, 0.28) * mix(0.72, 1.17, texture(stone, p.xz * 0.36).r);
	float quarry = 1.0 - smoothstep(0.72, 1.42, length((p.xz - quarry_center) / vec2(60.0, 80.0)));
	float seam = sin(p.y * 2.25 + sin(p.x * 0.12) * 0.7 + p.z * 0.08);
	vec3 limestone = rock * mix(vec3(0.96, 0.77, 0.57), vec3(1.32, 1.19, 0.95), seam * 0.5 + 0.5);
	mainland = mix(mainland, limestone, quarry * 0.92);
	float marsh = 1.0 - smoothstep(0.57, 1.08, length((p.xz - vec2(1377.0, -531.0)) / vec2(258.0, 94.0)));
	vec3 marl = mix(rock * vec3(1.11, 1.05, 0.91), grass * vec3(0.83, 0.89, 0.64), 0.28 + broad * 0.16);
	mainland = mix(mainland, marl, marsh * 0.88);
	float headland = 1.0 - smoothstep(0.36, 1.13, length((p.xz - vec2(1740.0, -611.0)) / vec2(91.0, 71.0)));
	mainland = mix(mainland, mix(rock * vec3(0.89, 0.91, 0.94), vegetation * 0.79, cover * 0.66), headland * 0.77);
	float alpine = smoothstep(110.0, 166.0, p.y) * smoothstep(2250.0, 2800.0, p.x);
	vec3 slate = rock * mix(vec3(0.72, 0.82, 0.85), vec3(1.03, 1.02, 0.99), seam * 0.5 + 0.5);
	mainland = mix(mainland, mix(slate, vegetation * 0.58, cover * 0.34), alpine);
	float red_cliffs = smoothstep(4050.0, 4340.0, p.x) * (1.0 - smoothstep(4530.0, 4860.0, p.x))
		* (1.0 - smoothstep(0.55, 0.95, n.y));
	mainland = mix(mainland, rock * mix(vec3(0.81, 0.49, 0.37), vec3(1.12, 0.78, 0.56), seam * 0.5 + 0.5), red_cliffs * 0.85);
	float east_dunes = ride_redbay_dunes(p.xz);
	sand_cover = max(sand_cover, east_dunes * smoothstep(0.52, 0.90, n.y));
	if (east_dunes > 0.0) {
		sand = mix(sand, ride_dune_sand(p.xz, grit, footprint), east_dunes);
	}
	float scrub_cover = cover * (1.0 - strand * 0.86) * (1.0 - sand_cover * 0.84)
		* (1.0 - quarry * 0.81) * (1.0 - alpine * 0.55);
	float harbor = harbor_ground_weight(p.xz);
	if (harbor > 0.0) {
		vec3 meadow = harbor_meadow(scrub, p.xz, vegetation, 1.0);
		vec3 crag = texture(harbor_rock, p.zy * vec2(0.16, 0.23)).rgb * weights.x
			+ texture(harbor_rock, p.xz * 0.14).rgb * weights.y
			+ texture(harbor_rock, p.xy * vec2(0.16, 0.23)).rgb * weights.z;
		float strata = ride_world_field(vec2(p.x * .086 + p.z * .041, p.y * .23 + p.z * .018));
		crag *= vec3(0.70, 0.75, 0.72) * mix(0.80, 1.10, strata);
		float folds = sin(p.x * .078 + cos(p.z * .092) * 1.8) * cos(p.z * .107);
		float bare = 1.0 - smoothstep(.44, .83, n.y + folds * .18);
		float thicket = smoothstep(-.47, .71, folds + .29 * sin(p.x * .193 + p.z * .143));
		meadow *= mix(vec3(.91, .97, .92), vec3(.62, .78, .57), thicket);
		float cape = smoothstep(4400.0, 4480.0, p.x) * (1.0 - smoothstep(4690.0, 4840.0, p.x));
		if (cape > 0.0) {
			// 岩层在崖面上间歇露出，第二层旋转采样减弱隔湾可见的重复纹理。
			vec2 skew = vec2(p.x * .76 + p.z * .34, p.z * .77 - p.x * .37);
			vec3 slabs = texture(harbor_rock, vec2(skew.x * .063, p.y * .108 + skew.y * .021)).rgb;
			float bedding = .5 + .5 * sin(p.y * .76 + skew.x * .102 + folds * 2.1);
			float joints = ride_world_field(vec2(skew.y * .081, skew.x * .056 + p.y * .028));
			vec3 weathered = mix(crag, slabs, .57) * vec3(.70, .80, .83);
			weathered *= mix(.84, 1.08, smoothstep(.05, .84, bedding * .24 + joints * .76));
			crag = mix(crag, weathered, cape * .95);
			float scrub_ribs = smoothstep(.11, .84, thicket * .61 + joints * .39);
			bare = mix(bare, bare * (1.0 - scrub_ribs * .61), cape);
			float hills = ride_world_field(skew * vec2(.033, .054) + vec2(17.0, 2.0));
			float canopy = smoothstep(.24, .79, hills * .77 + thicket * .23);
			float inland = smoothstep(6.0, 24.0, p.y) * smoothstep(.48, .87, n.y);
			vec3 woodland = mix(vec3(.051, .076, .046), vec3(.120, .159, .080), canopy);
			meadow = mix(meadow, woodland, cape * inland * smoothstep(22.0, 110.0, distance_to_eye)
				* (.40 + canopy * .58));
		}
		float exposed_rock = max(bare, strand * 0.90);
		mainland = mix(mainland, mix(meadow, crag, exposed_rock), harbor);
		scrub_cover = mix(scrub_cover, 1.0 - exposed_rock, harbor);
	}
	float continental = smoothstep(5010.0, 5290.0, p.x);
	if (continental > 0.0) {
		float watershed = ride_ground_noise(p.xz * .013, footprint * .013);
		float groves = smoothstep(.27, .79, watershed * .77 + patch * .23);
		vec3 undergrowth = vegetation * mix(vec3(1.25, 1.15, .91), vec3(.68, .85, .69), groves);
		float folds = ride_ground_noise(p.xz * .042 + vec2(12.0, 46.0), footprint * .042);
		float bedrock = (1.0 - smoothstep(.59, .93, n.y)) * smoothstep(.22, .67, folds);
		vec3 regional = mix(undergrowth, rock * vec3(.76, .80, .77), bedrock);
		float sierra = smoothstep(5130.0, 5280.0, p.x) * (1.0 - smoothstep(5720.0, 5980.0, p.x));
		sierra *= smoothstep(550.0, 630.0, p.z) * smoothstep(64.0, 82.0, p.y);
		if (sierra > 0.0) {
			// 潮湿沟谷在地表和散布林地上共用同一组色带。
			vec2 ridge = p.xz - vec2(5472.0, 620.0);
			float hollow = .5 + .31 * cos(ridge.x * .042 - ridge.y * .029 + sin(ridge.y * .024) * 1.23)
				+ .19 * sin(ridge.x * .019 + ridge.y * .051);
			float grain = ride_world_field(p.xz * .26 + vec2(53.0, 12.0));
			float woodland = smoothstep(.16, .75, hollow + (folds - .5) * .32)
				* smoothstep(.44, .84, n.y);
			float canopy_detail = ride_ground_noise(p.xz * .27 + vec2(47.0, 18.0), footprint * .27);
			vec3 evergreen = mix(vec3(.025, .045, .034), vec3(.075, .111, .067),
				grain * .68 + canopy_detail * .32);
			vec2 plane = vec2(ridge.x * .78 + ridge.y * .62, p.y + ridge.x * .095 - ridge.y * .13);
			vec3 ledge = texture(harbor_rock, plane * vec2(.069, .113)).rgb;
			vec3 plates = texture(harbor_rock, plane.yx * vec2(.043, .036) + vec2(.43, .21)).rgb;
			float bedding = ride_world_field(plane * vec2(.041, .154) + vec2(47.0, 24.0));
			float seams = smoothstep(.68, .92, ride_world_field(plane * vec2(.048, .36)));
			vec3 granite = mix(ledge, plates, .34 + grain * .23)
				* mix(vec3(.55, .64, .67), vec3(.89, .92, .91), bedding)
				* (1.0 - seams * .25);
			float fractures = smoothstep(.29, .68, 1.0 - hollow + (grain - .5) * .27)
				* (1.0 - smoothstep(.58, .98, n.y));
			float gravel = smoothstep(.37, .71, bedding * .73 + grain * .27)
				* (1.0 - smoothstep(.11, .55, woodland));
			vec3 duff = mix(regional * vec3(.62, .79, .70), evergreen, .29 + woodland * .70);
			duff = mix(duff, rock * vec3(.81, .88, .81), gravel * .34);
			vec3 highland = mix(duff, granite, smoothstep(.10, .76, fractures));
			regional = mix(regional, highland, sierra);
			bedrock = max(bedrock, fractures * sierra);
		}
		float mesa = smoothstep(5670.0, 5950.0, p.x + (watershed - .5) * 124.0)
			* (1.0 - smoothstep(6380.0, 6660.0, p.x + (watershed - .5) * 124.0));
		float stone_beds = .5 + .5 * sin(p.y * .57 + p.x * .031 + p.z * .022 + 2.3 * folds);
		vec3 sandstone = rock * mix(vec3(.91, .65, .45), vec3(1.34, 1.03, .71), stone_beds);
		vec3 dusty_meadow = mix(grass * vec3(1.31, 1.10, .75), rock * vec3(1.17, .88, .61),
			smoothstep(.29, .75, folds + patch * .12));
		vec3 mesa_ground = mix(dusty_meadow, sandstone, max(bedrock, (1.0 - n.y) * .85));
		continental *= smoothstep(.4, 7.0, p.y);
		mainland = mix(mainland, mix(regional, mesa_ground, mesa), continental);
		scrub_cover = mix(scrub_cover, (1.0 - bedrock) * mix(1.0, .48, mesa), continental);
	}
	vec3 color = mix(mainland, sand, sand_cover * 0.89);
	color *= mix(vec3(0.91, 0.91, 0.95), vec3(1.17, 1.12, 1.03), patch);
	float roughness = mix(0.80, 0.94, max(scrub_cover, sand_cover)) + (grit - 0.5) * 0.11;
	float rock_cover = (1.0 - scrub_cover) * (1.0 - sand_cover);
	float cut_detail = (1.0 - smoothstep(78.0, 140.0, distance_to_eye)) * rock_cover;
	float slope_toe = smoothstep(.35, .60, n.y) * (1.0 - smoothstep(.67, .86, n.y));
	float shore_toe = (1.0 - smoothstep(5.0, 13.0, p.y)) * (1.0 - smoothstep(.42, .75, n.y));
	float talus = max(slope_toe, shore_toe * .78) * smoothstep(.31, .62, patch + grit * .21) * cut_detail;
	float wet_rock = (1.0 - smoothstep(2.7, 6.5 + patch, p.y)) * rock_cover;
	color = mix(color, rock * vec3(1.21, 1.13, 1.01) * (.77 + .39 * grit), talus * .43);
	color *= mix(vec3(1.0), vec3(.69, .79, .84), wet_rock * .61);
	roughness = mix(roughness, .39 + grit * .24, wet_rock * .79);
	roughness += talus * .08 + scrub_cover * (1.0 - scrub_cover) * (grit - .42) * .19;
	vec3 weather = ride_ground_weather(p.xz, n.y, footprint, patch, grit, 0.92, 0.0, 0.0,
		color, roughness);

	float detail = ride_ground_relief(footprint);
	if (detail > 0.0) {
		vec2 scrub_relief = ride_ground_scan_normal(scrub_normal_map, uv);
		vec2 rock_y = ride_ground_scan_normal(stone_normal_map, p.xz * 0.14);
		vec3 rock_relief = vec3(rock_y.x, 0.0, rock_y.y) * weights.y;
		if (weights.x > 0.06) {
			vec2 rock_x = ride_ground_scan_normal(stone_normal_map, p.zy * 0.14);
			rock_relief += vec3(0.0, rock_x.y, rock_x.x) * weights.x;
		}
		if (weights.z > 0.06) {
			vec2 rock_z = ride_ground_scan_normal(stone_normal_map, p.xy * 0.14);
			rock_relief += vec3(rock_z.x, rock_z.y, 0.0) * weights.z;
		}
		vec3 relief = mix(rock_relief * 0.74, vec3(scrub_relief.x, 0.0, scrub_relief.y) * 0.42, scrub_cover);
		if (cut_detail > .01) {
			float slope = 1.0 - smoothstep(.64, .95, n.y);
			float rock_pixel = max(footprint, fwidth(p.y));
			vec2 section_x = rock_cut_gradient(p.zy, rock_pixel, .09);
			vec2 section_z = rock_cut_gradient(p.xy, rock_pixel, -.13);
			vec2 ledge = rock_cut_gradient(p.xz, footprint, .27) * weights.y * .42;
			vec3 cut = vec3(section_z.x * weights.z + ledge.x,
				section_x.y * weights.x + section_z.y * weights.z, section_x.x * weights.x + ledge.y);
			relief += (cut * slope * (1.0 - talus * .72) + rock_relief * (talus * .55 + slope * .11)) * cut_detail;
		}
		relief *= detail * ride_weather_relief(weather) * (1.0 - sand_cover * 0.58);
		NORMAL = normalize(mat3(VIEW_MATRIX) * (n + relief - n * dot(n, relief)));
	}
	float cloud = ride_weather_noise((p.xz + TIME * vec2(1.34, 0.57)) * 0.012);
	ALBEDO = color * mix(1.0, mix(0.78, 1.06, smoothstep(0.2, 0.8, cloud)), coast_sunlight);
	ROUGHNESS = roughness;
	SPECULAR = mix(mix(0.33, 0.24, max(scrub_cover, sand_cover)), .53, wet_rock);
}
