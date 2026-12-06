shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://assets/weather/ground_finish.gdshaderinc"

uniform sampler2D turf : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D turf_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D shingle : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D cliff : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D cliff_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D paving : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D paving_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D building_edges : repeat_disable, filter_linear_mipmap;
uniform vec4 edge_bounds;
uniform float night_level = 0.0;
instance uniform bool horizon_surface = false;

varying vec3 world_position;
varying vec3 world_normal;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	vec3 normal = normalize(world_normal);
	vec2 at = world_position.xz;
	float footprint = ride_ground_footprint(at);
	float patch = ride_ground_noise(at * .12, footprint * .12);
	float grain = ride_ground_noise(at * 2.4, footprint * 2.4);
	float tide = 1.0 - smoothstep(3.15, 4.05, world_position.y + (patch - .5) * .36);
	float steep = 1.0 - smoothstep(.71, .81, normal.y);
	float rock_weight = max(tide, steep);
	float shore = (1.0 - smoothstep(.65, 2.05, world_position.y)) * tide * (1.0 - steep);
	vec2 mask_uv = (at - edge_bounds.xy) / edge_bounds.zw;
	float edge = texture(building_edges, mask_uv).r;
	vec2 beyond = max(max(-mask_uv, mask_uv - vec2(1.0)), vec2(0.0)) * edge_bounds.zw;
	float beyond_map = length(beyond);
	edge *= 1.0 - smoothstep(0.0, 7.0, beyond_map);
	float stone_weight = smoothstep(.16, .79, edge + (patch - .5) * .18);
	float forest_floor = 0.5;
	vec3 far_finish = vec3(0.0);
	float distant = 0.0;
	if (horizon_surface) {
		float raised = smoothstep(10.0, 60.0, world_position.y);
		forest_floor = ride_ground_noise(at * .036, footprint * .036);
		float forest = smoothstep(.23, .66, patch * .41 + forest_floor * .59) * raised * (1.0 - steep * .76);
		vec3 pine = mix(vec3(.045, .081, .051), vec3(.105, .155, .091), forest_floor);
		vec3 coastal_stone = vec3(.112, .130, .116) * (.82 + forest_floor * .36);
		vec3 hillside = mix(coastal_stone, pine, forest);
		far_finish = mix(hillside, vec3(.076, .061, .047) * (.72 + forest_floor * .44), tide);
		distant = smoothstep(25.0, 310.0, beyond_map);
	}
	vec3 color = vec3(0.0);
	vec3 relief = vec3(0.0);
	float roughness = mix(.89, .78, stone_weight);

	vec3 dx = dFdx(world_position);
	vec3 dy = dFdy(world_position);
	if (distant < .999 && rock_weight < .999) {
		vec2 uv = at * .65;
		vec3 grass_scan = textureGrad(turf, uv, dx.xz * .65, dy.xz * .65).rgb;
		float grass_detail = dot(grass_scan, vec3(.28, .59, .13));
		float blades = clamp(grass_detail * 4.1 + .40, .56, 1.38);
		float mottling = ride_ground_noise(at * .63 + vec2(13.0, 29.0), footprint * .63);
		float green = clamp(patch * .62 + mottling * .30 + grain * .08, 0.0, 1.0);
		vec3 grass = mix(vec3(.080, .126, .026), vec3(.084, .235, .057), smoothstep(.20, .82, green)) * blades;
		vec2 grass_relief = textureGrad(turf_normal, uv, dx.xz * .65, dy.xz * .65).rg * 2.0 - 1.0;
		if (stone_weight > .001) {
			vec2 paving_uv = at * .49;
			vec3 slab = textureGrad(paving, paving_uv, dx.xz * .49, dy.xz * .49).rgb;
			float stone = dot(slab, vec3(.28, .59, .13));
			grass = mix(grass, vec3(.233, .243, .239) * (.72 + stone * .59), stone_weight);
			vec2 slab_relief = textureGrad(paving_normal, paving_uv, dx.xz * .49, dy.xz * .49).rg * 2.0 - 1.0;
			grass_relief = mix(grass_relief, slab_relief, stone_weight);
		}
		color = grass;
		relief = vec3(grass_relief.x, 0.0, grass_relief.y) * .17;
	}
	if (distant < .999 && rock_weight > .001) {
		vec3 weights = pow(abs(normal), vec3(4.0));
		weights /= max(dot(weights, vec3(1.0)), .001);
		vec3 scale = vec3(.49, .83, .49);
		vec3 uv = world_position * scale;
		vec3 ddx = dx * scale;
		vec3 ddy = dy * scale;
		vec3 axis_x = textureGrad(cliff, uv.zy, ddx.zy, ddy.zy).rgb;
		vec3 axis_y = textureGrad(cliff, uv.xz, ddx.xz, ddy.xz).rgb;
		vec3 axis_z = textureGrad(cliff, uv.xy, ddx.xy, ddy.xy).rgb;
		vec3 strata = axis_x * weights.x + axis_y * weights.y + axis_z * weights.z;
		vec3 rock = mix(strata * vec3(.66, .70, .71), strata * vec3(.43, .36, .31), tide);
		if (shore > .001) {
			vec3 gravel = textureGrad(shingle, at * 1.3, dx.xz * 1.3, dy.xz * 1.3).rgb;
			rock = mix(rock, gravel * vec3(.60, .53, .44), shore * mix(.38, .83, grain));
		}
		vec2 bump_x = textureGrad(cliff_normal, uv.zy, ddx.zy, ddy.zy).rg * 2.0 - 1.0;
		vec2 bump_y = textureGrad(cliff_normal, uv.xz, ddx.xz, ddy.xz).rg * 2.0 - 1.0;
		vec2 bump_z = textureGrad(cliff_normal, uv.xy, ddx.xy, ddy.xy).rg * 2.0 - 1.0;
		vec3 rock_relief = vec3(0.0, -bump_x.y, bump_x.x) * weights.x
			+ vec3(bump_y.x, 0.0, bump_y.y) * weights.y
			+ vec3(bump_z.x, -bump_z.y, 0.0) * weights.z;
		color = mix(color, rock, rock_weight);
		relief = mix(relief, rock_relief * .27, rock_weight);
		roughness = mix(roughness, mix(.77, .34, tide), rock_weight);
	}

	float cloud = ride_weather_noise(at * .012 + vec2(-.034, .017) * TIME);
	color = mix(color, far_finish, distant);
	relief *= 1.0 - distant;
	roughness = mix(roughness, .86, distant);
	color *= 1.0 - smoothstep(.35, .72, cloud) * .22 * (1.0 - night_level);
	float permeability = mix(.72, .15, max(stone_weight, rock_weight));
	vec3 wet = ride_ground_weather(at, normal.y, footprint, patch, grain,
		permeability, tide * .28, 0.0, color, roughness);
	relief *= ride_ground_relief(footprint) * ride_weather_relief(wet);
	NORMAL = mat3(VIEW_MATRIX) * normalize(normal + relief - normal * dot(relief, normal));
	ALBEDO = color;
	ROUGHNESS = clamp(roughness, .04, 1.0);
	SPECULAR = mix(.37, .52, max(tide, wet.x));
	CLEARCOAT = max(tide * .21, ride_ground_coat(wet, permeability, grain));
	CLEARCOAT_ROUGHNESS = ride_ground_coat_roughness(wet, footprint, grain);
}
