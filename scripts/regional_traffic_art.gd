extends RefCounted
## Shared meshes, collision rigs, and roadside fixtures for regional traffic.

const Network = preload("res://scripts/regional_traffic_network.gd")
const HeadlampHalo = preload("res://scripts/traffic_headlamp_halo.gdshader")
const TRAFFIC_MODELS := [
	preload("res://assets/models/traffic/sedan.glb"), preload("res://assets/models/traffic/suv.glb"),
	preload("res://assets/models/traffic/van.glb"), preload("res://assets/models/traffic/pickup.glb"),
]
const PersonModel = preload("res://scripts/regional_traffic_person_model.gd")
const VISIBLE_SPAWN_DISTANCE := 155.0
const CAR_FINISHES := ["#31485a", "#b8bab7", "#703f3c", "#414447", "#69726a", "#958e83", "#385352", "#625e68"]
const TOWN_CAR_FINISHES := ["#934e40", "#365570", "#beb6a1", "#56695e"]
const TOWN_TIRE_RADIUS := .326
const TOWN_HUB_HEIGHT := .317
const WALK_STRIDE := 1.24

class Vehicle:
	var body: AnimatableBody3D
	var brake: MeshInstance3D
	var left: MeshInstance3D
	var right: MeshInstance3D
	var wheels: Array[MeshInstance3D] = []
	var length: float
	var width: float
	var axles: Vector2
	var half_track: float
	var tire_radius: float
	var _wheel_angle := 0.0

	func roll_wheels(distance: float, heading: Vector3, front_heading: Vector3) -> void:
		_wheel_angle = fposmod(_wheel_angle - distance / tire_radius, TAU)
		var steer := clampf(Network.planar(heading).signed_angle_to(Network.planar(front_heading), Vector3.UP) * 1.6,
			-.46, .46)
		for index in range(wheels.size()):
			var side := -1.0 if index < 2 else 1.0
			var yaw := steer if index % 2 == 0 else 0.0
			wheels[index].rotation = Vector3(_wheel_angle * side, yaw + (PI if side < 0.0 else 0.0), 0.0)

	func update_brakes(previous: float, target: float, speed: float, delta: float) -> void:
		brake.visible = previous - minf(target, speed) > maxf(.002, delta * .48) \
			or (target <= .22 and speed <= .38)

	func reset_visuals() -> void:
		_wheel_angle = 0.0
		roll_wheels(0.0, Vector3.FORWARD, Vector3.FORWARD)
		brake.hide()
		if left != null:
			left.hide()
			right.hide()

class Person:
	const HIP_HEIGHT := PersonModel.HIP_HEIGHT
	const THIGH := PersonModel.THIGH
	const SHIN := PersonModel.SHIN
	const ANKLE_HEIGHT := .072
	const STANCE := .58
	const REACH := THIGH + SHIN - .002

	var body: Node3D
	var figure: Skeleton3D
	var _facing := 0.0

	func pose(cycle: float, stride: float, delta: float) -> void:
		var facing := body.rotation.y
		_facing = lerp_angle(_facing, facing, 1.0 - exp(-12.0 * delta)) if delta > 0.0 else facing
		figure.rotation.y = angle_difference(facing, _facing)
		var left := _foot(fposmod(cycle, 1.0), stride)
		var right := _foot(fposmod(cycle + .5, 1.0), stride)
		var hip_y := minf(HIP_HEIGHT - .009 * stride, minf(_hip_limit(left), _hip_limit(right)))
		figure.position.y = hip_y - HIP_HEIGHT
		var swing := sin(cycle * TAU) * stride
		figure.set_bone_pose_rotation(PersonModel.CHEST,
			Quaternion.from_euler(Vector3(.023 * stride, .11 * swing, .028 * cos(cycle * TAU) * stride)))
		figure.set_bone_pose_rotation(PersonModel.HEAD, Quaternion(Vector3.UP, -.063 * swing))
		_pose_leg(PersonModel.LEFT_HIP, left, hip_y)
		_pose_leg(PersonModel.RIGHT_HIP, right, hip_y)
		_pose_arm(PersonModel.LEFT_SHOULDER, swing, stride, -1.0)
		_pose_arm(PersonModel.RIGHT_SHOULDER, -swing, stride, 1.0)

	func _pose_arm(shoulder: int, swing: float, stride: float, side: float) -> void:
		figure.set_bone_pose_rotation(shoulder, Quaternion.from_euler(Vector3(.29 * swing - .04, 0, .062 * side)))
		figure.set_bone_pose_rotation(shoulder + 1, Quaternion(Vector3.RIGHT, .13 + stride * .16 + .11 * swing))

	func _foot(phase: float, stride: float) -> Vector2:
		var step := Vector2(WALK_STRIDE * (STANCE * .5 - phase), 0.0)
		if phase >= STANCE:
			var swing := (phase - STANCE) / (1.0 - STANCE)
			step.x = WALK_STRIDE * STANCE * (smoothstep(0.0, 1.0, swing) - .5)
			step.y = sin(swing * PI) * .127
		return step * stride + Vector2(0.0, ANKLE_HEIGHT)

	func _hip_limit(foot: Vector2) -> float:
		return sqrt(REACH ** 2 - foot.x ** 2) + foot.y

	func _pose_leg(bone: int, foot: Vector2, hip_y: float) -> void:
		var drop := hip_y - foot.y
		var flex := acos(clampf((drop ** 2 + foot.x ** 2 - THIGH ** 2 - SHIN ** 2) / (2.0 * THIGH * SHIN), -1.0, 1.0))
		var hip := atan2(foot.x, drop) + atan2(SHIN * sin(flex), THIGH + SHIN * cos(flex))
		figure.set_bone_pose_rotation(bone, Quaternion(Vector3.RIGHT, hip))
		figure.set_bone_pose_rotation(bone + 1, Quaternion(Vector3.RIGHT, -flex))
		figure.set_bone_pose_rotation(bone + 2, Quaternion(Vector3.RIGHT, flex - hip))

class SignalHead:
	var axis: int
	var lamps: Array[MeshInstance3D] = []

class SignalFixture:
	var root: Node3D
	var heads: Array[SignalHead] = []
	var signs: Array[Label3D] = []

	func show_phase(axis_a: int, axis_b: int, walk: bool) -> void:
		for head: SignalHead in heads:
			var lamp := axis_a if head.axis == 0 else axis_b
			for i in range(head.lamps.size()):
				head.lamps[i].visible = (lamp == i)
		for sign_node: Label3D in signs:
			sign_node.text = "WALK" if walk else "WAIT"
			sign_node.modulate = Color("#d9fff1") if walk else Color("#ff7134")

class FixtureMesh:
	var surfaces: Dictionary[Material, SurfaceTool] = {}

	func add(mesh: Mesh, placement: Transform3D, finish: Material) -> void:
		if not surfaces.has(finish):
			var surface := SurfaceTool.new()
			surface.begin(Mesh.PRIMITIVE_TRIANGLES)
			surface.set_material(finish)
			surfaces[finish] = surface
		surfaces[finish].append_from(mesh, 0, placement)

	func bake() -> ArrayMesh:
		var mesh := ArrayMesh.new()
		for surface: SurfaceTool in surfaces.values():
			surface.commit(mesh)
		return mesh

var _materials: Dictionary[String, StandardMaterial3D] = {}
var _cars: Dictionary[int, Dictionary] = {}
var _people: Dictionary[int, ArrayMesh] = {}
var _person_skin: Skin
var _widths := PackedFloat32Array([1.82, 1.94, 2.10, 2.10])
var _lengths := PackedFloat32Array([4.48, 4.82, 5.30, 5.30])
var _heights := PackedFloat32Array([1.43, 1.68, 2.21, 1.82])
var _box := BoxMesh.new()
var _lamp := CylinderMesh.new()
var _fabric := StandardMaterial3D.new()
var _headlights: StandardMaterial3D
var _position_lights: StandardMaterial3D
var _halo_mesh := QuadMesh.new()
var _halo_finish := ShaderMaterial.new()
var _beams: Array[WeakRef] = []
var _night_strength := 0.0

func _init() -> void:
	_lamp.radial_segments = 12
	_lamp.rings = 1
	_fabric.vertex_color_use_as_albedo = true
	_fabric.roughness = .90
	_headlights = _running_lamp("#828a88", "#fff1cc")
	_position_lights = _running_lamp("#771f24", "#db3b2f")
	_halo_finish.shader = HeadlampHalo
	_halo_mesh.material = _halo_finish

func set_night_level(level: float) -> void:
	var strength := clampf(level, 0.0, 1.0)
	_night_strength = strength
	_headlights.emission_energy_multiplier = .86 * strength
	_position_lights.emission_energy_multiplier = .51 * strength
	_halo_finish.set_shader_parameter("night_strength", strength)
	for index in range(_beams.size()-1,-1,-1):
		var beam := _beams[index].get_ref() as SpotLight3D
		if beam == null:
			_beams.remove_at(index)
		else:
			beam.light_energy = 1.05 * strength
			beam.visible = strength > .015

func vehicle(parent: Node3D, index: int, town := false) -> Vehicle:
	var kind: int = [0, 1, 0, 0, 2, 1, 0, 1][index % 8]
	if index % 16 == 12:
		kind = 3
	if town:
		kind = 1 if index == 2 else 0
	var result := Vehicle.new()
	result.length = (4.8 if kind == 1 else 4.25) if town else _lengths[kind]
	result.width = 1.69 if town else _widths[kind]
	result.axles = Vector2(-1.24, 1.27) if town else _axles(result.length)
	result.half_track = .84 if town else _half_track(result.width)
	result.tire_radius = TOWN_TIRE_RADIUS if town else (.32 if kind == 0 else .36)
	var height := 1.463 if town else _heights[kind]
	var hub_height := TOWN_HUB_HEIGHT if town else result.tire_radius
	if not _cars.has(kind):
		var asset: Node3D = TRAFFIC_MODELS[kind].instantiate()
		var parts := {}
		for part: MeshInstance3D in asset.find_children("*", "MeshInstance3D", true, false):
			parts[String(part.name)] = part.mesh
		asset.free()
		_cars[kind] = parts
	var model := _cars[kind]
	var suffix := "Town" if town else ""
	result.body = _body(parent, &"town_traffic")
	var beam := SpotLight3D.new()
	beam.position = Vector3(0,height*.46,-result.length*.5-.07)
	beam.rotation.x = -.115
	beam.spot_range = 14.0
	beam.spot_angle = 27.0
	beam.spot_attenuation = 1.35
	beam.light_color = Color("#fff1d4")
	beam.light_energy = 1.05 * _night_strength
	beam.visible = _night_strength > .015
	beam.distance_fade_enabled = true
	beam.distance_fade_begin = 29.0
	beam.distance_fade_length = 12.0
	result.body.add_child(beam)
	_beams.append(weakref(beam))
	# 单片绘制左右光晕，随原车灯和池中车身一起显隐。
	var halo := _lamp_mesh(beam, _halo_mesh)
	var shoulder := maxf(height * (.55 if kind == 2 else .61), hub_height + result.tire_radius + .13)
	var lens_width := 1.76 if town else result.width
	var lens_center := Vector3(0, shoulder - .165, -result.length * .5 - .09)
	halo.transform = beam.transform.affine_inverse() * _transform(lens_center,
		Vector3(lens_width * 1.34, .56, 1.0), Basis(Vector3.UP, PI))
	halo.visibility_range_end = 55.0
	halo.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var color: String = TOWN_CAR_FINISHES[index % TOWN_CAR_FINISHES.size()] if town \
		else CAR_FINISHES[index % CAR_FINISHES.size()]
	for section: String in ["Shell", "Detail"]:
		var visual := _mesh(result.body, model[section + suffix], Transform3D.IDENTITY, null)
		if section == "Detail":
			visual.visibility_range_end = 55.0
			visual.visibility_range_end_margin = 4.0
			visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for surface in visual.mesh.get_surface_count():
			match visual.mesh.surface_get_material(surface).resource_name:
				"Paint": visual.set_surface_override_material(surface, _paint_finish(color, kind == 2))
				"Head": visual.set_surface_override_material(surface, _headlights)
				"Tail": visual.set_surface_override_material(surface, _position_lights)
	result.brake = _lamp_mesh(result.body, model["Brake" + suffix])
	if not town:
		result.left = _lamp_mesh(result.body, model.Left)
		result.right = _lamp_mesh(result.body, model.Right)
	var distant := _mesh(result.body, model["DistantWheels" + suffix], Transform3D.IDENTITY, null)
	distant.visibility_range_begin = 36.0
	distant.visibility_range_begin_margin = 1.0
	for side: float in [-1.0, 1.0]:
		for station: float in [result.axles.x, result.axles.y]:
			var wheel := _mesh(result.body, model.Wheel,
				Transform3D(Basis.IDENTITY, Vector3(side * result.half_track, hub_height, station)), null)
			wheel.scale = Vector3.ONE * result.tire_radius
			wheel.visibility_range_end = 40.0
			wheel.visibility_range_end_margin = 1.0
			result.wheels.append(wheel)
	var shape := BoxShape3D.new()
	shape.size = Vector3(result.width, .92, result.length - .03) if town \
		else Vector3(result.width * .98, height - .12, result.length - .07)
	_collider(result.body, shape, .52 if town else height * .5 + .055)
	result.reset_visuals()
	return result

func _paint_finish(color: String, cargo: bool) -> StandardMaterial3D:
	var finish := _mat(color, .36 if cargo else .29, .12 if cargo else .26)
	finish.cull_mode = BaseMaterial3D.CULL_BACK
	finish.clearcoat_enabled = true
	finish.clearcoat = .63 if cargo else .84
	finish.clearcoat_roughness = .16 if cargo else .11
	return finish

func _lamp_mesh(body: Node3D, mesh: Mesh) -> MeshInstance3D:
	var lamp := _mesh(body, mesh, Transform3D.IDENTITY, null)
	lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return lamp

func _running_lamp(albedo: String, emission: String) -> StandardMaterial3D:
	var lens := StandardMaterial3D.new()
	lens.albedo_color = Color(albedo)
	lens.roughness = .28
	lens.emission_enabled = true
	lens.emission = Color(emission)
	lens.emission_energy_multiplier = 0.0
	return lens

static func in_near_view(camera: Camera3D, at: Vector3, distance_squared: float) -> bool:
	return camera != null and distance_squared < VISIBLE_SPAWN_DISTANCE ** 2 \
		and camera.is_position_in_frustum(at + Vector3.UP)

static func on_pavement(at: Vector3, heading: Vector3, surface_height: Callable, lift: float,
		axles: Vector2, half_track: float) -> Transform3D:
	if not surface_height.is_valid():
		return Transform3D(Basis.looking_at(heading), at)
	var forward := Network.planar(heading).normalized()
	var right := forward.cross(Vector3.UP)
	var front := at - forward * axles.x
	var rear := at - forward * axles.y
	var front_left: float = surface_height.call(front.x - right.x * half_track, front.z - right.z * half_track)
	var front_right: float = surface_height.call(front.x + right.x * half_track, front.z + right.z * half_track)
	var rear_left: float = surface_height.call(rear.x - right.x * half_track, rear.z - right.z * half_track)
	var rear_right: float = surface_height.call(rear.x + right.x * half_track, rear.z + right.z * half_track)
	var front_y := (front_left + front_right) * .5
	var rear_y := (rear_left + rear_right) * .5
	var wheelbase := axles.y - axles.x
	var track := half_track * 2.0
	var grade := (front_y - rear_y) / wheelbase
	var camber := (front_right - front_left + rear_right - rear_left) / (2.0 * track)
	var tangent := (forward + Vector3.UP * grade).normalized()
	var axle := (right + Vector3.UP * camber).slide(tangent).normalized()
	at.y = lerpf(front_y, rear_y, -axles.x / wheelbase) + lift
	return Transform3D(Basis(axle, axle.cross(tangent), -tangent), at)

static func _axles(length: float) -> Vector2:
	return Vector2(-length * .5 + .78, length * .5 - .82)

static func _half_track(width: float) -> float:
	return width * .5 - .111

func person(parent: Node3D, index: int, collidable := true) -> Person:
	if not _people.has(index):
		_people[index] = PersonModel.new(index, _fabric).mesh
	var result := Person.new()
	if collidable:
		var body := _body(parent, &"traffic_pedestrian")
		var shape := CapsuleShape3D.new()
		shape.height = 1.70
		shape.radius = .235
		_collider(body, shape, .85)
		result.body = body
	else:
		result.body = Node3D.new()
		result.body.hide()
		parent.add_child(result.body)
	result.figure = PersonModel.skeleton()
	result.body.add_child(result.figure)
	if _person_skin == null:
		_person_skin = result.figure.create_skin_from_rest_transforms()
	var visual := _mesh(result.figure, _people[index], Transform3D.IDENTITY, null)
	visual.skin = _person_skin
	visual.skeleton = visual.get_path_to(result.figure)
	visual.custom_aabb = AABB(Vector3(-.39, -.014, -.56), Vector3(.78, 1.80, 1.07))
	return result

func junction(parent: Node3D, network: Network, index: int) -> SignalFixture:
	var result := SignalFixture.new()
	result.root = Node3D.new()
	result.root.name = "Intersection_" + network.nodes[index].id
	parent.add_child(result.root)
	var datum := network.nodes[index]
	var paint := SurfaceTool.new()
	paint.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hardware := FixtureMesh.new()
	var has_paint := false
	for arm: Network.Arm in datum.arms:
		var road := network.roads[arm.road]
		var side := -1.0 if arm.at_start else 1.0
		if arm.crossing >= 0:
			var at := arm.station(road.center.length, arm.zebra)
			var left := -road.edge_at(at, -1.0) + .20
			var right := road.edge_at(at, 1.0) - .20
			var count := maxi(3, roundi((right - left) / .73))
			for stripe in range(count):
				var offset := lerpf(left, right, (stripe + .5) / count)
				_stripe(paint, road, at, offset - .178, offset + .178, Network.CROSSWALK_DEPTH)
			has_paint = true
		if datum.signaled and not arm.inbound.is_empty():
			var stop := arm.station(road.center.length, arm.gate)
			var a := road.median_at(stop) * side
			var b := side * (road.edge_at(stop, side) - .12)
			_stripe(paint, road, stop, minf(a, b), maxf(a, b), .30)
			_signal_head(result, hardware, road, arm, side)
			has_paint = true
	if has_paint:
		paint.generate_normals()
		var material := _mat("#dfe0cf", .93)
		paint.set_material(material)
		var markings := _mesh(result.root, paint.commit(), Transform3D.IDENTITY, null)
		markings.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if not hardware.surfaces.is_empty():
		_mesh(result.root, hardware.bake(), Transform3D.IDENTITY, null)
	return result

func _signal_head(fixture: SignalFixture, hardware: FixtureMesh, road: Network.Road, arm: Network.Arm, side: float) -> void:
	var holder := Node3D.new()
	fixture.root.add_child(holder)
	var at := arm.station(road.center.length, arm.zebra - 1.6)
	var edge := maxf(road.paved_half_width, road.edge_at(at, side))
	holder.position = road.offset(at, side * (edge + road.sidewalk_width + .18), road.sidewalk_height)
	holder.basis = Basis.looking_at(-arm.outward)
	var finish := _mat("#777d79", .46, .28)
	var casing := _mat("#494d48", .69)
	var shell := _mat("#b8913e", .57)
	var cap := _mat("#161d1d", .80)
	var reach := road.sidewalk_width + maxf(0.0, edge - road.edge_at(at, side)) + .95
	var frame := holder.transform
	hardware.add(_box, frame * _transform(Vector3(0, 2.18, 0), Vector3(.13, 4.36, .13)), finish)
	hardware.add(_box, frame * _transform(Vector3(-reach * .5, 4.23, 0), Vector3(reach, .12, .12)), finish)
	hardware.add(_box, frame * _transform(Vector3(-reach, 3.84, 0), Vector3(.48, 1.12, .22)), shell)
	hardware.add(_box, frame * _transform(Vector3(-reach, 3.84, .125), Vector3(.424, 1.055, .034)), casing)
	var head := SignalHead.new()
	head.axis = arm.axis
	for i in range(3):
		var y := 4.169 - i * .329
		hardware.add(_box, frame * _transform(Vector3(-reach, y + .123, .234), Vector3(.308, .071, .23)), cap)
		var dim := ["#492b29", "#4d432e", "#233c30"][i] as String
		var lit := ["#ff3a24", "#ffc124", "#35ff81"][i] as String
		var lens_axis := Basis(Vector3.RIGHT, PI * .5)
		var lens := Vector3(-reach, y, .155)
		hardware.add(_lamp, frame * _transform(lens, Vector3(.284, .035, .284), lens_axis), _mat(dim, .49))
		var glow := _mesh(holder, _lamp, _transform(lens + Vector3.BACK * .021, Vector3(.246, .03, .246), lens_axis), _mat(lit, .41, 0.0, true))
		glow.hide()
		head.lamps.append(glow)
	fixture.heads.append(head)
	if arm.crossing < 0:
		return
	var zebra := arm.station(road.center.length, arm.zebra)
	for road_side: float in [-1.0, 1.0]:
		var post := Node3D.new()
		fixture.root.add_child(post)
		var across := road_side * (road.edge_at(zebra, road_side) + road.sidewalk_width + .13)
		post.position = road.offset(zebra, across, road.sidewalk_height)
		var along := Network.planar(road.center.direction(zebra)).normalized()
		post.basis = Basis.looking_at(along.cross(Vector3.UP) * road_side)
		hardware.add(_box, post.transform * _transform(Vector3(0, 1.26, 0), Vector3(.085, 2.52, .085)), finish)
		hardware.add(_box, post.transform * _transform(Vector3(0, 2.41, 0), Vector3(.41, .295, .15)), cap)
		var face := _label(post, "WAIT", 38, .0042, Vector3(0, 2.41, .083))
		fixture.signs.append(face)

func limit_sign(parent: Node3D, sign: Network.RoadSign) -> Node3D:
	var post := Node3D.new()
	post.name = "SpeedLimit%d" % sign.mph
	post.position = sign.at
	post.basis = Basis.looking_at(-sign.facing)
	parent.add_child(post)
	var steel := _mat("#777f83", .55, .34)
	var almost_black := _mat("#262b2d", .93)
	var white := _mat("#eeeede", .77)
	_basic(post, Vector3(0, 1.41, 0), Vector3(.084, 2.82, .055), steel)
	_basic(post, Vector3(0, 2.62, .041), Vector3(.61, .76, .056), almost_black)
	_basic(post, Vector3(0, 2.62, .073), Vector3(.55, .70, .019), white)
	var title := _label(post, "SPEED\nLIMIT", 44, .00305, Vector3(0, 2.758, .086))
	title.modulate = Color("#181d1f")
	var number := _label(post, str(sign.mph), 76, .0042, Vector3(0, 2.458, .086))
	number.modulate = Color("#181d1f")
	return post

func _label(parent: Node3D, words: String, font_size: int, pixel: float, at: Vector3) -> Label3D:
	var label := Label3D.new()
	label.text = words
	label.font_size = font_size
	label.outline_size = 0
	label.pixel_size = pixel
	label.position = at
	parent.add_child(label)
	return label

func _stripe(surface: SurfaceTool, road: Network.Road, at: float, left: float, right: float, depth: float) -> void:
	var height := road.surface + .023
	var a := road.offset(at - depth * .5, left, height)
	var b := road.offset(at - depth * .5, right, height)
	var c := road.offset(at + depth * .5, left, height)
	var d := road.offset(at + depth * .5, right, height)
	for point: Vector3 in [a, c, b, b, c, d]:
		surface.add_vertex(point)

func _body(parent: Node3D, group: StringName) -> AnimatableBody3D:
	var body := AnimatableBody3D.new()
	body.collision_layer = 0
	body.collision_mask = 0
	body.sync_to_physics = false
	body.hide()
	body.add_to_group(group)
	parent.add_child(body)
	return body

func _collider(body: Node3D, shape: Shape3D, height: float) -> void:
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position.y = height
	body.add_child(collider)

func _mesh(parent: Node3D, mesh: Mesh, placement: Transform3D, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.transform = placement
	parent.add_child(node)
	return node

func _basic(parent: Node3D, at: Vector3, size: Vector3, material: Material) -> void:
	_mesh(parent, _box, _transform(at, size), material)

func _transform(at: Vector3, size: Vector3, basis := Basis.IDENTITY) -> Transform3D:
	return Transform3D(basis.scaled_local(size), at)

func _mat(hex: String, roughness: float, metallic := 0.0, emitting := false) -> StandardMaterial3D:
	var key := hex + str(roughness) + str(metallic) + str(emitting)
	if not _materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(hex)
		material.roughness = roughness
		material.metallic = metallic
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		if emitting:
			material.emission_enabled = true
			material.emission = Color(hex)
			material.emission_energy_multiplier = 1.3
		_materials[key] = material
	return _materials[key]
