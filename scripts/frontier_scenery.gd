extends Node3D

var _world: Node3D
var _mainland: Node3D
var _concrete := _material(Color("#b6b6a8"), .86)
var _steel := _material(Color("#427b7b"), .46)
var _red_stone := _material(Color("#a65f47"), .94)
var _sand_stone := _material(Color("#c88462"), .95)

static func ground_material() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = preload("res://assets/coast/frontier_ground.gdshader")
	material.set_shader_parameter("scrub", preload("res://assets/coast/ground0_albedo.png"))
	material.set_shader_parameter("stone", preload("res://assets/coast/ground1_albedo.png"))
	return material

func build(world: Node3D, mainland: Node3D) -> void:
	_world = world
	_mainland = mainland
	for segment: Dictionary in mainland.regional.segments:
		if segment.get("bridge", false):
			_bridge(segment)
		if segment.get("frontier", false) and not segment.city:
			_signs(segment)
	_cableway()
	_marina()
	_arch()

func _bridge(segment: Dictionary) -> void:
	var points: PackedVector3Array = segment.points
	var half_width := float(segment.width) * .5
	var width := half_width + 1.72
	var deck := PackedVector3Array()
	var rails := PackedVector3Array()
	var fascia := PackedVector3Array()
	var previous := _bridge_row(points, 0, width)
	# 在高架桥首尾各向切线外侧延伸 1.2 m 碰撞翼缘，彻底焊死相邻高架或坡道接缝处的楔形微缝。
	var start_cap := _bridge_cap_row(points, 0, -1.2, width)
	_append_deck_strip(deck, start_cap, previous)
	var station := 0.0
	var next_pier := 29.0
	for index: int in range(1, points.size()):
		var row := _bridge_row(points, index, width)
		station += points[index - 1].distance_to(points[index])
		var midpoint := points[index - 1].lerp(points[index], .5)
		var clearance := _clearance(midpoint)
		_append_deck_strip(deck, previous, row)
		for edge: int in [0, row.size() - 1]:
			var at := row[edge]
			var from := previous[edge]
			if minf(_clearance(at), _clearance(from)) < .52:
				continue
			_quad(fascia, from, from - Vector3.UP * .88, at, at - Vector3.UP * .88)
			_quad(rails, from, from + Vector3.UP * 1.05, at, at + Vector3.UP * 1.05)
		if station >= next_pier:
			next_pier += 77.0
			if clearance > 2.6:
				_pier(midpoint, points[index] - points[index - 1], width)
		previous = row
	var end_cap := _bridge_cap_row(points, points.size() - 1, 1.2, width)
	_append_deck_strip(deck, previous, end_cap)
	if not deck.is_empty():
		deck.append_array(rails)
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(deck)
		shape.backface_collision = true
		var body := StaticBody3D.new()
		body.name = "FrontierBridge_" + segment.id
		body.add_to_group("frontier_bridge")
		var collision := CollisionShape3D.new()
		collision.shape = shape
		body.add_child(collision)
		add_child(body)
	_faces(fascia, _concrete)
	_faces(rails, _steel)
	if segment.id == "i86_emerald_bridge":
		for fraction: float in [.39, .63]:
			_bridge_tower(points, roundi((points.size() - 1) * fraction), width)

func _bridge_row(points: PackedVector3Array, index: int, width: float) -> PackedVector3Array:
	var forward := (points[mini(index + 1, points.size() - 1)] - points[maxi(0, index - 1)]).slide(Vector3.UP)
	var lateral := forward.normalized().cross(Vector3.UP)
	var row := PackedVector3Array()
	var columns := ceili(width)
	for column: int in range(-columns, columns + 1):
		var at := points[index] + lateral * (width * float(column) / columns)
		at.y = _world.height_at(at.x, at.z)
		row.append(at)
	return row

func _bridge_cap_row(points: PackedVector3Array, index: int, extend_m: float, width: float) -> PackedVector3Array:
	var forward := (points[mini(index + 1, points.size() - 1)] - points[maxi(0, index - 1)]).slide(Vector3.UP).normalized()
	var lateral := forward.cross(Vector3.UP)
	var origin := points[index] + forward * extend_m
	var row := PackedVector3Array()
	var columns := ceili(width)
	for column: int in range(-columns, columns + 1):
		var at := origin + lateral * (width * float(column) / columns)
		at.y = _world.height_at(at.x, at.z)
		row.append(at)
	return row

func _append_deck_strip(deck: PackedVector3Array, previous: PackedVector3Array, row: PackedVector3Array) -> void:
	for column: int in range(1, row.size()):
		var inner := row[column - 1]
		var outer := row[column]
		var old_inner := previous[column - 1]
		var old_outer := previous[column]
		if maxf(maxf(_clearance(inner), _clearance(outer)),
				maxf(_clearance(old_inner), _clearance(old_outer))) > .015:
			_quad(deck, old_outer, old_inner, outer, inner)

func _clearance(at: Vector3) -> float:
	return at.y - _mainland.height_at(at.x, at.z)

func _pier(at: Vector3, forward: Vector3, width: float) -> void:
	var basis := Basis.looking_at(forward.slide(Vector3.UP))
	var floor_y := minf(_mainland.height_at(at.x, at.z), at.y - 2.0) - .4
	var height := at.y - floor_y - .85
	for side: float in [-.54, .54]:
		var center := at + basis.x * width * side
		center.y = floor_y + height * .5
		_box(center, Vector3(2.8, height, 2.6), _concrete, basis)
	_box(at - Vector3.UP * 1.45, Vector3(width * 1.72, 1.2, 3.7), _concrete, basis)

func _bridge_tower(points: PackedVector3Array, index: int, width: float) -> void:
	var at := points[index]
	var basis := Basis.looking_at((points[index + 1] - points[index - 1]).slide(Vector3.UP))
	for side: float in [-1.0, 1.0]:
		var base := at + basis.x * (width + 2.3) * side
		var top := base + Vector3.UP * 42.0
		var foot := Vector3(base.x, _mainland.height_at(base.x, base.z) - 1.0, base.z)
		_beam(foot, top, Vector2(3.0, 3.0), _concrete)
		for direction: int in [-1, 1]:
			for tier: int in range(1, 5):
				var anchor := points[index + direction * tier * 14] + basis.x * (width - .35) * side
				_beam(top - Vector3.UP * (6.0 - tier), anchor, Vector2(.16, .16), _steel)
	_box(at + Vector3.UP * 26.0, Vector3(width * 2.0 + 5.5, 2.0, 2.8), _concrete, basis)

func _signs(segment: Dictionary) -> void:
	var points: PackedVector3Array = segment.points
	var label := String(segment.title).get_slice(" · ", 1)
	for direction: int in [1, -1]:
		var index := 13 if direction > 0 else points.size() - 14
		var forward := (points[index + direction] - points[index]).slide(Vector3.UP).normalized()
		var at := points[index] + forward.cross(Vector3.UP) * (float(segment.width) * .5 + 2.4)
		at.y = _world.height_at(at.x, at.z)
		_mainland._road_sign(at, atan2(-forward.x, -forward.z),
			String(segment.title).get_slice(" · ", 0), label)

func _cableway() -> void:
	var start := _ground(Vector2(8508, -1394)) + Vector3.UP * 13.0
	var end := _ground(Vector2(8785, -1566)) + Vector3.UP * 13.0
	for fraction: float in [0.0, .48, 1.0]:
		var top := start.lerp(end, fraction)
		var foot := _ground(Vector2(top.x, top.z))
		top.y = maxf(top.y, foot.y + 9.0)
		_beam(foot, top, Vector2(1.3, 1.3), _steel)
		_box(top, Vector3(6.5, .54, 1.7), _steel)
		if fraction == .48:
			for offset: float in [-1.8, 1.8]:
				var lateral := Vector3(offset, 0, 0)
				_beam(start + lateral, top + lateral, Vector2(.08, .08), _steel)
				_beam(top + lateral, end + lateral, Vector2(.08, .08), _steel)
			var cabin := top.lerp(end, .58)
			_box(cabin - Vector3.UP * 3.2, Vector3(3.6, 3.2, 2.8), _steel)
			_box(cabin - Vector3.UP * 2.7, Vector3(3.69, 1.05, 2.89), _concrete)

func _marina() -> void:
	for z: float in [-145.0, -98.0, -51.0]:
		var shore_x := 9170.0
		while _world.height_at(shore_x, z) < 2.0 and shore_x < 9250.0:
			shore_x += 3.0
		var pier := Vector3(shore_x - 29.0, 1.9, z)
		_box(pier, Vector3(59.0, .55, 4.8), _concrete)
		for offset: float in [-23.0, -9.0, 8.0, 23.0]:
			for side: float in [-2.0, 2.0]:
				_box(pier + Vector3(offset, -1.6, side), Vector3(.42, 4.8, .42), _steel)
			var hull := _box(pier + Vector3(offset, -1.46, 8.2), Vector3(3.3, 1.2, 9.1), _concrete)
			hull.rotation.y = -.13
			_box(hull.position + Vector3.UP * .95, Vector3(2.7, .76, 4.5), _steel)
			_box(hull.position + Vector3.UP * 3.95, Vector3(.09, 5.6, .09), _steel)

func _arch() -> void:
	var center := _ground(Vector2(9080, 1435))
	var direction := Vector3(.93, 0, .36).normalized()
	var span := PackedVector3Array()
	for index: int in range(13):
		var angle := PI * float(index) / 12.0
		var at := center + direction * cos(angle) * 39.0
		at.y = _world.height_at(at.x, at.z) - 4.0 + sin(angle) * 32.0
		span.append(at)
	for index: int in range(1, span.size()):
		var width := lerpf(10.8, 5.1, sin(PI * (float(index) - .5) / 12.0))
		_beam(span[index - 1], span[index], Vector2(width, 7.2), _red_stone)
		_beam(span[index - 1] + Vector3.UP * 1.5, span[index] + Vector3.UP * 1.5,
			Vector2(width * .84, 7.5), _sand_stone)

func _ground(at: Vector2) -> Vector3:
	return Vector3(at.x, _world.height_at(at.x, at.y), at.y)

func _beam(from: Vector3, to: Vector3, size: Vector2, material: StandardMaterial3D) -> void:
	var direction := to - from
	var up := Vector3.FORWARD if absf(direction.normalized().y) > .98 else Vector3.UP
	_box((from + to) * .5, Vector3(size.x, size.y, direction.length() + .04),
		material, Basis.looking_at(direction, up))

func _box(at: Vector3, size: Vector3, material: StandardMaterial3D, basis := Basis.IDENTITY) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = box
	instance.material_override = material
	instance.transform = Transform3D(basis, at)
	add_child(instance)
	return instance

func _faces(vertices: PackedVector3Array, material: StandardMaterial3D) -> void:
	if vertices.is_empty():
		return
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for vertex: Vector3 in vertices:
		surface.add_vertex(vertex)
	surface.generate_normals()
	var mesh := MeshInstance3D.new()
	mesh.mesh = surface.commit()
	mesh.material_override = material
	add_child(mesh)

static func _quad(vertices: PackedVector3Array, first: Vector3, second: Vector3,
		third: Vector3, fourth: Vector3) -> void:
	for point: Vector3 in [first, second, third, second, fourth, third]:
		vertices.append(point)

static func _material(color: Color, roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material
