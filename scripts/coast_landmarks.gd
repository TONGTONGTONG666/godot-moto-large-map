extends Node3D

const GOLD := Color("#f2c47b")
const LIGHTHOUSE_ENERGY := 4.3
const LampVolume := preload("res://assets/weather/lamp_volume_cone.gdshader")

var stops: Array[Dictionary] = []
var _world: Node3D
var _materials: Dictionary = {}
var _lens: StandardMaterial3D
var _lighthouse_lamp: SpotLight3D
var _lighthouse_beam: MeshInstance3D
var _beam_finish: ShaderMaterial

func setup(world: Node3D) -> void:
	_world = world
	var paint := StandardMaterial3D.new()
	paint.albedo_color = GOLD
	paint.roughness = .82
	world.mats["tour_gold"] = paint
	var frame: Transform3D = world.lookout_frame
	var deck_y: float = world.Layout.road_height(-44.0)-.08
	var lookout := PackedVector3Array([
		frame*Vector3(0, deck_y, 7), frame*Vector3(4.5, deck_y, 5),
		frame*Vector3(9.5, deck_y, 3),
	])
	_make_stop("bay", "海湾观景台", "沿木栈台入口驶入，停在金色框内。", 0, lookout, false)
	var town := PackedVector3Array([Vector3(322,0,-172), Vector3(318,0,-175), Vector3(311,0,-178)])
	_grade(town)
	_make_stop("town", "镇上咖啡站", "沿镇中心的南北街驶入遮阳棚旁。", 4, town)
	var forest: Vector3 = world.routes[world.trail_index].points[66]
	var trail := PackedVector3Array([forest-Vector3(0,0,12), forest+Vector3(2.8,0,-5), forest+Vector3(6.1,0,0)])
	_grade(trail)
	_make_stop("forest", "林道驿站", "从西岸土路拐进碎石车位。", world.trail_index, trail)
	_make_stop("south", "南岬灯塔", "灯塔下的白线入口通往停靠区。", 0, _coastal_access(1.49))
	_make_stop("north", "北岸渔栈", "沿北岸路肩驶入旧渔栈。", 0, _coastal_access(-1.6))
	for road_index: int in range(world.routes.size()):
		var road: Dictionary = world.routes[road_index]
		for stop: Dictionary in world.mainland.stops:
			if stop.road != road.id:
				continue
			var access: PackedVector3Array = stop.access
			_grade(access)
			_make_stop(stop.id, stop.title, stop.clue, road_index, access, true, false, road.dirt)

func _coastal_access(angle: float) -> PackedVector3Array:
	var point: Vector3 = _world.Layout.road_point(angle)
	var before: Vector3 = _world.Layout.road_point(angle-.02)
	var tangent := (point-before).slide(Vector3.UP).normalized()
	var inward := (-point).slide(Vector3.UP)
	inward = (inward-tangent*inward.dot(tangent)).normalized()
	var path := PackedVector3Array([
		point-tangent*13.0, point-tangent*6.0+inward*3.0, point+inward*7.0,
		point+tangent*5.0+inward*9.0,
	])
	_grade(path)
	return path

func _grade(path: PackedVector3Array) -> void:
	for i: int in range(path.size()):
		var point := path[i]
		point.y = _world.height_at(point.x, point.z)
		path[i] = point

func _make_stop(id: String, title: String, clue: String, road: int,
		access: PackedVector3Array, build_pullout := true, build_shelter := true, dirt := false) -> void:
	var point := access[-1]
	var direction := (point-access[-2]).slide(Vector3.UP).normalized()
	var bay := Node3D.new()
	bay.name = "Stop_"+id
	bay.transform = Transform3D(Basis.looking_at(direction), point)
	add_child(bay)
	if build_pullout:
		var surface := PackedVector3Array()
		for i: int in range(access.size()-1):
			var span := access[i].distance_to(access[i+1])
			var steps := maxi(2, ceili(span))
			for step: int in range(steps):
				surface.append(access[i].lerp(access[i+1], float(step)/steps))
		surface.append(point)
		for meter: int in range(1, 5):
			surface.append(point+direction*float(meter))
		_grade(surface)
		dirt = dirt or id == "forest"
		_world.City.road(_world, surface, 5.4, "dirt" if dirt else "asphalt", .068, 6)
		_world.pullouts.append({"points": surface, "dirt": dirt})
	for side: float in [-1.0, 1.0]:
		_bay_line(bay, Vector3(side*1.75, 0, -2.5), Vector3(side*1.75, 0, 2.5), not build_pullout)
		_bay_line(bay, Vector3(-1.75, 0, side*2.5), Vector3(1.75, 0, side*2.5), not build_pullout)
	var sign_point := bay.transform*Vector3(-3.7, 0, -1.9)
	if build_pullout:
		sign_point.y = _world.height_at(sign_point.x, sign_point.z)
	_box(self, sign_point+Vector3.UP*.76, Vector3(.11, 1.52, .11), Color("#465455"))
	var sign := Label3D.new()
	sign.text = title
	sign.font = SystemFont.new()
	sign.font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei"])
	sign.font_size = 46
	sign.outline_size = 11
	sign.pixel_size = .007
	sign.modulate = GOLD
	sign.position = sign_point+Vector3.UP*1.7
	sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sign.visibility_range_end = 90.0
	add_child(sign)
	stops.append({"id": id, "title": title, "clue": clue, "road": road, "access": access, "bay": bay})
	if id == "bay" or not build_shelter:
		return
	var shelter := Node3D.new()
	shelter.transform = bay.transform.translated_local(Vector3(-6.7, 0, -2.2))
	if id == "south" or id == "north":
		var road_point: Vector3 = _world.curve.get_closest_point(point)
		var inland := (point-road_point).slide(Vector3.UP).normalized()
		shelter.position = point+inland*5.5+direction*4.8
	shelter.position.y = _world.height_at(shelter.position.x, shelter.position.z)
	add_child(shelter)
	if id == "south":
		_build_lighthouse(shelter)
	else:
		_build_shelter(shelter, id)

func _bay_line(bay: Node3D, from: Vector3, to: Vector3, level: bool) -> void:
	var points := PackedVector3Array()
	for i: int in range(6):
		points.append(bay.transform*from.lerp(to, float(i)/5.0))
	if not level:
		var painted_line: MeshInstance3D = _world.City.road(_world, points, .12, "tour_gold", .119)
		painted_line.reparent(bay)
	else:
		var length := from.distance_to(to)
		var center := (from+to)*.5+Vector3.UP*.043
		_box(bay, center, Vector3(length, .016, .12) if from.z == to.z else Vector3(.12, .016, length), GOLD)

func _build_shelter(parent: Node3D, id: String) -> void:
	var timber := Color("#755742")
	var trim: Color = {"town": Color("#2c635b"), "forest": Color("#5e694e"), "north": Color("#486b80")}[id]
	_box(parent, Vector3(0,.14,0), Vector3(5.5,.28,3.8), Color("#a69a85"))
	_box(parent, Vector3(0,1.36,-1.54), Vector3(5.12,2.4,.23), timber)
	_box(parent, Vector3(0,2.66,0), Vector3(5.85,.18,3.95), trim)
	var roof := _box(parent, Vector3(0,2.85,0), Vector3(5.65,.16,3.68), trim)
	roof.rotation.x = -.14
	for x: float in [-2.45,2.45]:
		for z: float in [-1.55,1.55]:
			_box(parent, Vector3(x,1.42,z), Vector3(.17,2.52,.17), timber)
	for x: int in range(-5, 6):
		_box(parent, Vector3(x*.48,2.46,1.85), Vector3(.46,.24,.09), trim if x%2 == 0 else Color("#dcd1b8"))
	_box(parent, Vector3(0,.91,-.62), Vector3(3.65,.11,.71), Color("#be9d75"))
	_box(parent, Vector3(0,.59,-.62), Vector3(3.43,.62,.58), timber)
	for x: float in [-1.4, -.72, .65, 1.35]:
		_box(parent, Vector3(x,.99,-.61), Vector3(.31,.12,.31), trim)
	_solid(parent, Vector3(0,1.02,0), Vector3(5.5,2.15,3.8))

func _build_lighthouse(parent: Node3D) -> void:
	var red := Color("#a24739")
	var cream := Color("#e1d6be")
	_cylinder(parent, .0, 1.85, 1.85, .48, Color("#8c8980"))
	for i: int in range(4):
		_cylinder(parent, .45+i*2.15, 1.44-i*.115, 1.325-i*.115, 2.15, cream if i%2 == 0 else red)
	_cylinder(parent, 9.02, 1.53, 1.53, .23, Color("#344c50"))
	var glass := _cylinder(parent, 9.25, 1.02, 1.02, 1.46, Color("#ffcf81"), true)
	_lens = glass.material_override.duplicate()
	_lens.emission_energy_multiplier = 0.0
	glass.material_override = _lens
	_lighthouse_lamp = SpotLight3D.new()
	_lighthouse_lamp.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_lighthouse_lamp.position = Vector3(0,9.86,0)
	_lighthouse_lamp.rotation.x = -.14
	_lighthouse_lamp.light_color = Color("#ffd3a1")
	_lighthouse_lamp.light_energy = 0.0
	_lighthouse_lamp.spot_range = 100.0
	_lighthouse_lamp.spot_angle = 13.0
	_lighthouse_lamp.hide()
	parent.add_child(_lighthouse_lamp)
	if DisplayServer.get_name() != "headless":
		_mount_lighthouse_beam()
	_cylinder(parent, 10.71, 1.45, .0, 1.12, red)
	_solid(parent, Vector3(0,4.8,0), Vector3(2.5,9.6,2.5))

func _mount_lighthouse_beam() -> void:
	var cone := CylinderMesh.new()
	cone.height = 1.0
	cone.top_radius = .025
	cone.bottom_radius = 1.0
	cone.radial_segments = 24
	cone.cap_top = false
	cone.cap_bottom = false
	_beam_finish = ShaderMaterial.new()
	_beam_finish.shader = LampVolume
	_beam_finish.render_priority = 1
	_lighthouse_beam = MeshInstance3D.new()
	_lighthouse_beam.name = "SouthCapeLighthouseBeam"
	_lighthouse_beam.mesh = cone
	_lighthouse_beam.material_override = _beam_finish
	_lighthouse_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_lighthouse_beam.visibility_range_end = 150.0
	_lighthouse_beam.transform = Transform3D(Basis(Vector3.RIGHT, PI * .5)
		.scaled_local(Vector3(9.0, 92.0, 9.0)), Vector3(0, 0, -47.0))
	_lighthouse_beam.hide()
	_lighthouse_lamp.add_child(_lighthouse_beam)

var _water_clock := 0.0

func _process(delta: float) -> void:
	if _lighthouse_lamp.visible:
		_water_clock = fposmod(_water_clock + delta * .33, TAU)
		_lighthouse_lamp.rotation.y = _water_clock

func _box(parent: Node3D, point: Vector3, size: Vector3, color: Color, glow := false) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _mesh(parent, mesh, point, color, glow)

func set_dusk(enabled: bool) -> void:
	set_night_level(float(enabled))

func set_night_level(level: float) -> void:
	_lens.emission_energy_multiplier = level
	_lighthouse_lamp.light_energy = LIGHTHOUSE_ENERGY * level
	_lighthouse_lamp.visible = level > 0.0
	if is_instance_valid(_lighthouse_beam):
		_lighthouse_beam.visible = level > .02
		_beam_finish.set_shader_parameter(&"night_level", level * .86)

func _cylinder(parent: Node3D, base: float, bottom: float, top: float, height: float, color: Color, glow := false) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = bottom
	mesh.top_radius = top
	mesh.height = height
	mesh.radial_segments = 32
	mesh.rings = 1
	return _mesh(parent, mesh, Vector3(0,base+height*.5,0), color, glow)

func _mesh(parent: Node3D, mesh: Mesh, point: Vector3, color: Color, glow: bool) -> MeshInstance3D:
	var key := color.to_html()+str(glow)
	if not _materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = .72
		material.emission_enabled = glow
		material.emission = color
		_materials[key] = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = point
	instance.material_override = _materials[key]
	parent.add_child(instance)
	return instance

func _solid(parent: Node3D, point: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.add_to_group("large_building")
	body.position = point
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	parent.add_child(body)
