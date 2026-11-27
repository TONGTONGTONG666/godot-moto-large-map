extends Node3D

const Network := preload("res://scripts/regional_traffic_network.gd")
const Mirrors := preload("res://scripts/ride_mirrors.gd")

const GULL_SHADER := """
shader_type spatial;
render_mode cull_disabled;
void vertex() {
	float seed = float(INSTANCE_ID);
	float angle = seed * 2.4 + TIME * (0.10 + 0.021 * mod(seed, 4.0));
	float radius = 9.0 + mod(seed * 3.7, 12.0);
	vec2 radial = vec2(cos(angle), sin(angle));
	vec2 forward = vec2(-radial.y, radial.x);
	float span = abs(VERTEX.x);
	float beat = sin(TIME * 4.7 + seed) * smoothstep(0.48, 0.88, sin(angle * 2.0 + seed));
	VERTEX.y += span * (beat * 0.32 + sign(VERTEX.x) * 0.12) + sin(angle * 1.8) * 1.1;
	VERTEX.xz = radial * (radius + VERTEX.x) + forward * VERTEX.z;
}
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.91;
}
"""

const AIR_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform float coast_sunlight = 1.0;
void vertex() {
	float seed = float(INSTANCE_ID) * 2.39996;
	float phase = TIME * (0.30 + 0.16 * fract(seed)) + seed;
	bool leaf = INSTANCE_ID % 12 == 0;
	float turn = phase * 2.7;
	if (leaf) {
		VERTEX *= vec3(0.036, 0.077, 0.036);
		VERTEX.xz = vec2(cos(turn), sin(turn)) * VERTEX.x;
		COLOR.rgb = vec3(0.34, 0.25, 0.085);
	} else {
		VERTEX = (INV_VIEW_MATRIX * vec4(VERTEX * 0.009, 0.0)).xyz;
		COLOR.rgb = vec3(0.94, 0.72, 0.35);
	}
	VERTEX *= coast_sunlight * (0.68 + 0.32 * sin(turn));
	VERTEX += vec3(1.76 * sin(phase), 0.44 * cos(phase * 1.39), 0.68 * sin(turn));
}
void fragment() {
	ALBEDO = COLOR.rgb;
}
"""

static func make_batch(label: String, mesh: Mesh, finish: Material, poses: Array[Transform3D],
		max_distance: float, motion_margin := 0.0) -> MultiMeshInstance3D:
	var group := MultiMeshInstance3D.new()
	group.name = label
	group.position = poses[0].origin
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = mesh
	batch.instance_count = poses.size()
	var bounds := AABB()
	var mesh_bounds := mesh.get_aabb()
	for index in poses.size():
		var local := poses[index]
		local.origin -= group.position
		batch.set_instance_transform(index, local)
		var instance_bounds := local * mesh_bounds
		bounds = instance_bounds if index == 0 else bounds.merge(instance_bounds)
	batch.custom_aabb = bounds.grow(motion_margin)
	group.multimesh = batch
	group.material_override = finish
	group.layers = Mirrors.VERGE_DETAIL_LAYER
	group.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	group.visibility_range_end = max_distance
	return group

func build(path: Network.Path, shore: PackedVector2Array, world: Node3D) -> ShaderMaterial:
	var rng := RandomNumberGenerator.new()
	rng.seed = 72401
	var poses: Array[Transform3D] = []
	if not shore.is_empty():
		for index in 12:
			var edge := shore[floori((index + .5) * shore.size() / 12.0)]
			var station := clampf((edge.x - path.sample(0.0).x) / maxf(.01, path.sample(path.length).x - path.sample(0.0).x), 0.0, 1.0)
			var altitude := path.sample(station * path.length).y + rng.randf_range(20.0, 36.0)
			poses.append(Transform3D(Basis.IDENTITY, Vector3(edge.x, altitude, edge.y - rng.randf_range(25.0, 45.0))))
		add_child(make_batch("CapeBayGulls", _gull_mesh(), _material(GULL_SHADER), poses, 500.0, 24.0))
	poses.clear()
	for index in 48:
		var station := rng.randf_range(31.0, 142.0)
		var verge := path.direction(station).cross(Vector3.UP).normalized()
		var side := -1.0 if index % 2 == 0 else 1.0
		var at := path.sample(station) + verge * side * rng.randf_range(6.8, 14.0)
		at.y = world.height_at(at.x, at.z) + rng.randf_range(.85, 2.9)
		poses.append(Transform3D(Basis.IDENTITY, at))
	var air := _material(AIR_SHADER)
	var flake := QuadMesh.new()
	flake.orientation = PlaneMesh.FACE_Z
	add_child(make_batch("CapeAir", flake, air, poses, 135.0, 2.4))
	return air

func _material(code: String) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = code
	var finish := ShaderMaterial.new()
	finish.shader = shader
	return finish

func _gull_mesh() -> ArrayMesh:
	var skin := SurfaceTool.new()
	skin.begin(Mesh.PRIMITIVE_TRIANGLES)
	skin.set_normal(Vector3.UP)
	var breast := Vector3(0, -.055, .18)
	var tail := Vector3(0, .01, -.27)
	var beak := Vector3(0, .035, .31)
	for side: float in [-1.0, 1.0]:
		var root := Vector3(side * .09, 0, .07)
		var elbow := Vector3(side * .43, .09, .11)
		var wrist := Vector3(side * .43, .07, -.09)
		skin.set_color(Color(.80, .79, .73))
		for point: Vector3 in [breast, beak, root, breast, root, tail, root, elbow, wrist, root, wrist, tail]:
			skin.add_vertex(point)
		skin.set_color(Color(.39, .42, .43))
		for point: Vector3 in [elbow, Vector3(side * .80, .025, -.16), wrist]:
			skin.add_vertex(point)
	return skin.commit()
