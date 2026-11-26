extends Node3D

const RoadData = preload("res://scripts/american_routes.gd")
const TireDynamics = preload("res://scripts/ride_dynamics.gd")
const Harbor = preload("res://scripts/harbor_corridor.gd")
const HarborPaving = preload("res://assets/weather/harbor_paving.gdshader")
const MedianFinish := preload("res://assets/weather/median_concrete.gdshader")
const ConcreteScan := preload("res://assets/coast/city_apartment_modular_urban_apartments_facade_plaster_diff_1k.jpg")
const CapeAsphalt := preload("res://assets/cape_showcase/road/cape_asphalt.tres")
const CapeShoulder := preload("res://assets/cape_showcase/road/cape_shoulder.tres")
const SHOWCASE_ROADS := [&"us20_cape", &"beacon_harbor_access"]
const CHUNK_SIZE := 160.0
const PAINT_OFFSET := .075

class RoadSurface:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var road_coordinates := PackedVector2Array()
	var use_station_data := false

	func triangle(first: Vector3, second: Vector3, third: Vector3, up: bool = true,
			coordinates := PackedVector2Array()) -> void:
		var normal := (third - first).cross(second - first)
		if normal.length_squared() < .00000001:
			return
		if up and normal.y < 0.0:
			var swap := second
			second = third
			third = swap
			normal = -normal
			if not coordinates.is_empty():
				var second_uv := coordinates[1]
				coordinates[1] = coordinates[2]
				coordinates[2] = second_uv
		normal = normal.normalized()
		for point: Vector3 in [first, second, third]:
			vertices.append(point)
			normals.append(normal)
			uvs.append(Vector2(point.x, point.z) * .25)
		if use_station_data and coordinates.is_empty():
			# The junction uses the planar finish, with no lane or shoulder mask.
			road_coordinates.append_array(PackedVector2Array([Vector2(2.0, 0.0), Vector2(2.0, 0.0),
				Vector2(2.0, 0.0)]))
		else:
			road_coordinates.append_array(coordinates)

	func quad(first: Vector3, second: Vector3, third: Vector3, fourth: Vector3, up: bool = true) -> void:
		triangle(first, second, third, up)
		triangle(second, fourth, third, up)

	func paved_quad(first: Vector3, second: Vector3, third: Vector3, fourth: Vector3,
			coordinates: PackedVector2Array, up := true) -> void:
		triangle(first, second, third, up, coordinates.slice(0, 3))
		triangle(second, fourth, third, up, PackedVector2Array([coordinates[1], coordinates[3], coordinates[2]]))

	func mesh() -> ArrayMesh:
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		if not road_coordinates.is_empty():
			arrays[Mesh.ARRAY_TEX_UV2] = road_coordinates
		var result := ArrayMesh.new()
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return result

var _world: Node3D
var _surfaces: Dictionary = {}
var _junctions: Dictionary = {}
var harbor_materials: Array[ShaderMaterial] = []
var showcase_asphalt: ShaderMaterial

func build(world: Node3D, data: RoadData) -> void:
	_world = world
	for junction: Dictionary in data.junctions:
		_junctions[junction.id] = {"at": junction.at, "degree": junction.degree, "radius": 0.0,
			"corners": PackedVector2Array()}
	for segment: Dictionary in data.segments:
		for id: String in [segment.from, segment.to]:
			var junction: Dictionary = _junctions[id]
			if junction.degree >= 2:
				junction.radius = maxf(junction.radius, float(segment.width) * .5 + .35)
	for segment: Dictionary in data.segments:
		_build_segment(segment)
	for junction: Dictionary in _junctions.values():
		_build_junction(junction)
	for site: Dictionary in data.landmarks:
		_build_pullout(site.access)
	_flush()

func _build_segment(segment: Dictionary) -> void:
	var points: PackedVector3Array = segment.points
	var distances := _distances(points)
	var length: float = distances[-1]
	var from: Dictionary = _junctions[segment.from]
	var to: Dictionary = _junctions[segment.to]
	var start := _frame_at(points, distances, from.radius)
	var finish := _frame_at(points, distances, length - float(to.radius))
	var half_width := float(segment.width) * .5
	_add_corners(from, start, half_width)
	_add_corners(to, finish, half_width)
	var samples: Array[Dictionary] = [start]
	for index: int in range(1, points.size() - 1):
		if distances[index] <= float(start.along) or distances[index] >= float(finish.along):
			continue
		samples.append(_frame(points[index], points[index + 1] - points[index - 1], distances[index]))
	samples.append(finish)
	var texture_origin := float(String(segment.id).hash() % 1009)
	for sample: Dictionary in samples:
		var margin := minf(sample.along - float(start.along), float(finish.along) - sample.along)
		sample.fade = smoothstep(0.0, 14.0, margin)
		sample.texture_station = float(sample.along) + texture_origin
	for index: int in range(1, samples.size()):
		_pave(segment, samples[index - 1], samples[index], length)

func _pave(segment: Dictionary, first: Dictionary, last: Dictionary, length: float) -> void:
	var width := float(segment.width) * .5
	var lanes: int = segment.lanes_each_way
	var lane_width: float = segment.lane_width
	var start_median := RoadData.median_half(segment, first.along, length)
	var end_median := RoadData.median_half(segment, last.along, length)
	var lane_middle := (float(first.along) + float(last.along)) * .5
	var paint := lane_middle > float(_junctions[segment.from].radius) + 4.0 \
		and lane_middle < length - float(_junctions[segment.to].radius) - 4.0
	var dashed := fposmod(lane_middle, 9.4) < 4.7
	var lift: float = segment.surface_offset
	var harbor := Harbor.ROADS.has(segment.id)
	var showcase := SHOWCASE_ROADS.has(StringName(segment.id))
	var asphalt := "cape_asphalt" if showcase else ("harbor_asphalt" if harbor else "asphalt")
	var yellow := "cape_yellow" if showcase else ("harbor_yellow" if harbor else "yellow")
	var white := "cape_white" if showcase else ("harbor_white" if harbor else "white")
	var widths := Vector2(width, width)
	if segment.category == "interstate":
		_strip("median", first, last, -start_median, start_median, -end_median, end_median, .026)
		if minf(start_median, end_median) >= 1.6:
			_barrier(first, last)
	else:
		_strips(asphalt, first, last, -width, width, -width, width, lift, widths)
	for side: float in [-1.0, 1.0]:
		if segment.category == "interstate":
			_strips(asphalt, first, last, start_median * side, width * side,
				end_median * side, width * side, lift, widths)
			if paint:
				_line(yellow, first, last, (start_median + .23) * side,
					(end_median + .23) * side, .12)
		elif paint:
			_line(yellow, first, last, .14 * side, .14 * side, .10)
		if segment.sidewalks:
			var walk := width + float(segment.sidewalk_width)
			_strip("harbor_walk" if harbor else "sidewalk", first, last, width * side, walk * side,
				width * side, walk * side,
				segment.sidewalk_offset)
		elif paint:
			_line(white, first, last, (width - .42) * side, (width - .42) * side, .13)
		if not segment.sidewalks:
			var shoulder_width := (3.3 if segment.category == "interstate" else 2.55) if harbor else 1.62
			var shoulder := "cape_shoulder" if showcase else ("harbor_shoulder" if harbor else "regional_shoulder")
			_shoulder(first, last, width, shoulder_width, side, lift, shoulder)
		if paint and dashed:
			for lane: int in range(1, lanes):
				_line(white, first, last, (start_median + lane * lane_width) * side,
					(end_median + lane * lane_width) * side, .11)

func _shoulder(first: Dictionary, last: Dictionary, width: float, band: float, side: float,
		lift: float, material: String) -> void:
	var base: Vector3 = first.at
	var end: Vector3 = last.at
	for fraction: Vector2 in [Vector2(0, .46), Vector2(.46, 1)]:
		var from_width := (width + band * fraction.x * float(first.fade)) * side
		var to_width := (width + band * fraction.y * float(first.fade)) * side
		var last_from := (width + band * fraction.x * float(last.fade)) * side
		var last_to := (width + band * fraction.y * float(last.fade)) * side
		var start_normal: Vector3 = first.side
		var end_normal: Vector3 = last.side
		var surface := _surface(material, base.lerp(end, .5))
		var measure_from: float = first.fade if material == "harbor_shoulder" else first.along
		var measure_to: float = last.fade if material == "harbor_shoulder" else last.along
		# A visual skirt only. It meets the existing pavement at the inner edge.
		surface.paved_quad(
			_ground(base + start_normal * from_width, lerpf(lift, .012, fraction.x)),
			_ground(base + start_normal * to_width, lerpf(lift, .012, fraction.y)),
			_ground(end + end_normal * last_from, lerpf(lift, .012, fraction.x)),
			_ground(end + end_normal * last_to, lerpf(lift, .012, fraction.y)),
			PackedVector2Array([Vector2(fraction.x, measure_from), Vector2(fraction.y, measure_from),
				Vector2(fraction.x, measure_to), Vector2(fraction.y, measure_to)]))

func _build_junction(junction: Dictionary) -> void:
	if junction.degree < 2:
		return
	var center: Vector3 = junction.at
	var border: PackedVector2Array = junction.corners
	var center_flat := Vector2(center.x, center.z)
	var corner_radius := float(junction.radius) - .35
	for step: int in 12:
		border.append(center_flat + Vector2.RIGHT.rotated(TAU * step / 12.0) * corner_radius)
	var hull := Geometry2D.convex_hull(border)
	var surface := _surface("asphalt", center)
	for index: int in range(1, hull.size()):
		var first := Vector3(hull[index - 1].x, 0.0, hull[index - 1].y)
		var last := Vector3(hull[index].x, 0.0, hull[index].y)
		_drape_triangle(surface, Vector3(center.x, 0.0, center.z), first, last)

func _drape_triangle(surface: RoadSurface, a: Vector3, b: Vector3, c: Vector3) -> void:
	# Keep the paving against the graded ground even where several slopes meet.
	if maxf(a.distance_squared_to(b), maxf(b.distance_squared_to(c), c.distance_squared_to(a))) <= 5.0:
		surface.triangle(_ground(a, RoadData.SURFACE_OFFSET), _ground(b, RoadData.SURFACE_OFFSET),
			_ground(c, RoadData.SURFACE_OFFSET))
		return
	var ab := a.lerp(b, .5)
	var bc := b.lerp(c, .5)
	var ca := c.lerp(a, .5)
	_drape_triangle(surface, a, ab, ca)
	_drape_triangle(surface, ab, b, bc)
	_drape_triangle(surface, ca, bc, c)
	_drape_triangle(surface, ab, bc, ca)

func _build_pullout(path: PackedVector3Array) -> void:
	var lead := path[1].lerp(path[0], .48)
	var points := PackedVector3Array([lead, path[1], path[2], path[3], path[3] + Vector3.BACK * 4.0])
	for index: int in range(1, points.size()):
		var direction := points[index] - points[index - 1]
		var first := _frame(points[index - 1], points[mini(points.size() - 1, index)] - points[maxi(0, index - 2)], 0.0)
		var last := _frame(points[index], points[mini(points.size() - 1, index + 1)] - points[index - 1], 0.0)
		if direction.length_squared() > .1:
			_strip("pullout", first, last, -2.8, 2.8, -2.8, 2.8, .059)

func _add_corners(junction: Dictionary, frame: Dictionary, extent: float) -> void:
	var point: Vector3 = frame.at
	var side: Vector3 = frame.side * extent
	var corners: PackedVector2Array = junction.corners
	corners.append(Vector2(point.x + side.x, point.z + side.z))
	corners.append(Vector2(point.x - side.x, point.z - side.z))
	junction.corners = corners

func _barrier(first: Dictionary, last: Dictionary) -> void:
	var origin: Vector3 = first.at
	var finish: Vector3 = last.at
	var surface := _surface("median_barrier", origin.lerp(finish, .5))
	var right_start: Vector3 = first.side * .15
	var right_end: Vector3 = last.side * .15
	var high := Vector3.UP * .79
	var a: float = first.texture_station
	var b: float = last.texture_station
	for side: float in [-1.0, 1.0]:
		var start: Vector3 = origin + right_start * side
		var end: Vector3 = finish + right_end * side
		if side > 0.0:
			surface.paved_quad(start, end, start + high, end + high,
				PackedVector2Array([Vector2(0, a), Vector2(0, b), Vector2(1, a), Vector2(1, b)]), false)
		else:
			surface.paved_quad(end, start, end + high, start + high,
				PackedVector2Array([Vector2(0, b), Vector2(0, a), Vector2(1, b), Vector2(1, a)]), false)
	surface.paved_quad(origin - right_start + high, origin + right_start + high,
		finish - right_end + high, finish + right_end + high,
		PackedVector2Array([Vector2(1, a), Vector2(1, a), Vector2(1, b), Vector2(1, b)]))

func _line(material: String, first: Dictionary, last: Dictionary,
		start: float, finish: float, width: float) -> void:
	var half := width * .5
	_strip(material, first, last, start - half, start + half, finish - half, finish + half, PAINT_OFFSET)

func _strips(material: String, first: Dictionary, last: Dictionary,
		left_start: float, right_start: float, left_end: float, right_end: float, lift: float,
		widths := Vector2.ZERO) -> void:
	var count := maxi(1, ceili(absf(right_start - left_start) / 2.8))
	for lane: int in count:
		var low := float(lane) / count
		var high := float(lane + 1) / count
		_strip(material, first, last, lerpf(left_start, right_start, low), lerpf(left_start, right_start, high),
			lerpf(left_end, right_end, low), lerpf(left_end, right_end, high), lift, widths)

func _strip(material: String, first: Dictionary, last: Dictionary,
		left_start: float, right_start: float, left_end: float, right_end: float, lift: float,
		widths := Vector2.ZERO) -> void:
	var origin: Vector3 = first.at
	var destination: Vector3 = last.at
	var start_side: Vector3 = first.side
	var end_side: Vector3 = last.side
	var surface := _surface(material, origin.lerp(destination, .5))
	var a := _ground(origin + start_side * left_start, lift)
	var b := _ground(origin + start_side * right_start, lift)
	var c := _ground(destination + end_side * left_end, lift)
	var d := _ground(destination + end_side * right_end, lift)
	if widths != Vector2.ZERO:
		# Legacy harbor paving uses the junction fade, while the Cape finish
		# needs metres along the route for seals, tracks, and patch placement.
		var measure_from: float = first.texture_station if material == "asphalt" else (
			first.along if material == "cape_asphalt" else first.fade)
		var measure_to: float = last.texture_station if material == "asphalt" else (
			last.along if material == "cape_asphalt" else last.fade)
		surface.paved_quad(a, b, c, d,
			PackedVector2Array([Vector2(left_start / widths.x, measure_from), Vector2(right_start / widths.x, measure_from),
				Vector2(left_end / widths.y, measure_to), Vector2(right_end / widths.y, measure_to)]))
	elif material in ["harbor_walk", "sidewalk"]:
		surface.paved_quad(a, b, c, d, PackedVector2Array([Vector2(0, first.along), Vector2(1, first.along),
			Vector2(0, last.along), Vector2(1, last.along)]))
	else:
		surface.quad(a, b, c, d)

func _ground(point: Vector3, lift: float) -> Vector3:
	return Vector3(point.x, _world.height_at(point.x, point.z) + lift, point.z)

func _surface(material: String, at: Vector3) -> RoadSurface:
	var cell := Vector2i(floori(at.x / CHUNK_SIZE), floori(at.z / CHUNK_SIZE))
	if not _surfaces.has(cell):
		_surfaces[cell] = {}
	var chunk: Dictionary = _surfaces[cell]
	if not chunk.has(material):
		var road := RoadSurface.new()
		road.use_station_data = material == "asphalt"
		chunk[material] = road
	return chunk[material]

func _flush() -> void:
	var walk := _material("#a6a194")
	walk.albedo_texture = ConcreteScan
	var median := ShaderMaterial.new()
	median.shader = MedianFinish
	median.set_shader_parameter("concrete_scan", ConcreteScan)
	var materials := {"asphalt": _world.mats.asphalt, "pullout": _material("#6c6f6c"),
		"sidewalk": walk, "median": _material("#586c47"),
		"median_barrier": median, "white": _material("#e2decb"), "yellow": _material("#eabf49"),
		"regional_shoulder": _world.mats.dirt}
	var base: StandardMaterial3D = _world.mats.asphalt
	materials["harbor_asphalt"] = _harbor_material(0, base.albedo_color)
	materials["harbor_shoulder"] = _harbor_material(1, Color.WHITE)
	materials["harbor_white"] = _harbor_material(2, Color("#d0cfc0"))
	materials["harbor_yellow"] = _harbor_material(2, Color("#d5a64d"))
	materials["harbor_walk"] = _harbor_material(3, Color("#aaa79d"))
	showcase_asphalt = CapeAsphalt.duplicate() as ShaderMaterial
	showcase_asphalt.set_shader_parameter("road_half_width_m", RoadData.US_LANE_WIDTH + .8)
	showcase_asphalt.set_shader_parameter("asphalt_tint", Color("#e0e2e4"))
	var showcase_shoulder := CapeShoulder.duplicate() as ShaderMaterial
	harbor_materials.append_array([showcase_asphalt, showcase_shoulder])
	materials["cape_asphalt"] = showcase_asphalt
	materials["cape_shoulder"] = showcase_shoulder
	materials["cape_white"] = _harbor_material(2, Color("#bcb8a4"))
	materials["cape_yellow"] = _harbor_material(2, Color("#bd8c48"))
	for chunk: Dictionary in _surfaces.values():
		for kind: String in chunk:
			var surface: RoadSurface = chunk[kind]
			if surface.vertices.is_empty():
				continue
			var instance := MeshInstance3D.new()
			instance.name = "Regional_" + kind
			instance.mesh = surface.mesh()
			instance.material_override = materials[kind]
			match kind:
				"asphalt": instance.set_meta("ride_road_half_width_m", 5.6)
				"regional_shoulder": instance.set_meta("ride_road_half_width_m", 1.62)
				"sidewalk": instance.set_meta("ride_road_half_width_m", RoadData.SIDEWALK_WIDTH)
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if kind != "median_barrier" \
				else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			add_child(instance)
			if kind in ["asphalt", "sidewalk", "median", "pullout", "harbor_asphalt", "harbor_walk", "cape_asphalt"]:
				TireDynamics.add_tire_surface(instance, kind == "median")
			elif kind == "median_barrier":
				var body := StaticBody3D.new()
				body.add_to_group("guardrail")
				var collision := CollisionShape3D.new()
				var shape := instance.mesh.create_trimesh_shape() as ConcavePolygonShape3D
				shape.backface_collision = true
				collision.shape = shape
				body.add_child(collision)
				instance.add_child(body)
	_surfaces.clear()

func _harbor_material(kind: int, color: Color) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = HarborPaving
	material.set_shader_parameter("surface_kind", kind)
	material.set_shader_parameter("paint", color)
	material.set_shader_parameter("asphalt", preload("res://assets/surfaces/asphalt_02_color.jpg"))
	material.set_shader_parameter("asphalt_normal", preload("res://assets/surfaces/asphalt_02_normal.jpg"))
	material.set_shader_parameter("asphalt_roughness", preload("res://assets/surfaces/asphalt_02_roughness.jpg"))
	material.set_shader_parameter("gravel", preload("res://assets/surfaces/brown_mud_rocks_01_color.jpg"))
	material.set_shader_parameter("scrub", preload("res://assets/coast/ground0_albedo.png"))
	harbor_materials.append(material)
	return material
func _material(color: String) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(color)
	material.roughness = .89
	return material

func _distances(points: PackedVector3Array) -> PackedFloat32Array:
	var result := PackedFloat32Array([0.0])
	for index: int in range(1, points.size()):
		var span := points[index] - points[index - 1]
		result.append(result[-1] + Vector2(span.x, span.z).length())
	return result

func _frame_at(points: PackedVector3Array, distances: PackedFloat32Array, along: float) -> Dictionary:
	for index: int in range(1, points.size()):
		if distances[index] >= along or index == points.size() - 1:
			var factor := inverse_lerp(distances[index - 1], distances[index], along)
			return _frame(points[index - 1].lerp(points[index], factor), points[index] - points[index - 1], along)
	return {}

func _frame(at: Vector3, direction: Vector3, along: float) -> Dictionary:
	return {"at": at, "side": direction.cross(Vector3.UP).normalized(), "along": along}
