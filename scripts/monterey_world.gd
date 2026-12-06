extends Node3D

const Traffic = preload("res://scripts/coast_traffic.gd")
const TrafficArt = preload("res://scripts/regional_traffic_art.gd")
const Paving = preload("res://assets/monterey/monterey_asphalt.gdshader")
const Ocean = preload("res://assets/coast/ocean.gdshader")
const WindowInterior = preload("res://assets/monterey/monterey_window.gdshader")
const SignLightbox = preload("res://assets/monterey/monterey_sign_lightbox.gdshader")
const STREET_NAMES := ["Cannery Row", "Wave Street", "Wave St", "Foam Street", "Foam St"]
const TEXTURES := ["asphalt", "brick", "wood_siding", "concrete", "metal_roof", "stucco", "roof_tiles", "coastal_rock"]
const CELL := 24.0
const WALL_FINISHES := ["monterey_concrete", "monterey_wood_siding", "monterey_stucco", "monterey_brick",
	"monterey_brick_warm", "monterey_stucco_ochre", "monterey_wood_blue", "monterey_door_wood",
	"monterey_stone_plinth"]
const is_monterey := true

class TrafficAdapter extends Traffic:
	func start(network: Dictionary, world: Node3D) -> void:
		_world = world
		set_regional_network(network)

	func step(delta: float, at: Vector3, allowed: bool) -> void:
		regional.step(delta, at, allowed)

var mainland: Node3D:
	get: return self
var regional: Node3D:
	get: return self
var town_traffic := TrafficAdapter.new()
var world_life: Node3D
var routes: Array[Dictionary] = []
var segments: Array[Dictionary] = []
var terminals: Array[Dictionary] = []
var bounds: Rect2
var outline := PackedVector2Array()
var coastlines: Array[PackedVector2Array] = []
var land_polygons: Array[PackedVector2Array] = []
var spawn_position := Vector3.ZERO
var spawn_yaw := 0.0
var loaded_chunks := 0
var road_controls: Array = []
var intersections: Array = []

var _grid := PackedFloat32Array()
var _grid_size: Vector2i
var _grid_origin: Vector2
var _grid_step: float
var _road_cells: Dictionary = {}
var _materials: Dictionary[String, Material] = {}
var _windows: Array[ShaderMaterial] = []
var _paver: StandardMaterial3D
var _sign: ShaderMaterial
var _neon: StandardMaterial3D
var _clay: StandardMaterial3D
var _lamp_glass: StandardMaterial3D
var _lamp_sites := PackedVector3Array()
var _street_sites := PackedVector3Array()
var street_tree_count := 0
var shore_prop_count := 0
var _chunks: Array[MeshInstance3D] = []
var _probes: Array[ReflectionProbe] = []
var _lamps: Array[SpotLight3D] = []
var _sea: ShaderMaterial
var _night := -1.0
var _fixture_preset := -1
var _probe_revision := 0
var _last_stream := Vector2.INF
var _road_seams: Array[Dictionary] = []

func _ready() -> void:
	var data := _json("monterey_world_data")
	var index := _json("monterey_chunks_index")
	var field: Dictionary = data.terrain
	_grid_size = Vector2i(field.nx, field.nz)
	_grid_origin = Vector2(field.origin_xz[0], field.origin_xz[1])
	_grid_step = float(field.step)
	for row: Array in field.heights:
		_grid.append_array(PackedFloat32Array(row))
	bounds = Rect2(_grid_origin, Vector2(_grid_size - Vector2i.ONE) * _grid_step)
	outline = PackedVector2Array([bounds.position, Vector2(bounds.end.x, bounds.position.y),
		bounds.end, Vector2(bounds.position.x, bounds.end.y)])
	for source: Array in data.get("land_polygons", []):
		var polygon := PackedVector2Array()
		for point: Array in source:
			polygon.append(Vector2(point[0], point[1]))
		if polygon.size() >= 3:
			land_polygons.append(polygon)
	if land_polygons.is_empty():
		land_polygons.append(outline)
	for source: Array in data.coastlines:
		var line := PackedVector2Array()
		for point: Array in source:
			line.append(Vector2(point[0], point[1]))
		coastlines.append(line)
	_build_roads(data)
	var spawn: Dictionary = data.manifest.spawn
	spawn_position = _point(spawn.pos)
	spawn_position.y = height_at(spawn_position.x, spawn_position.z) + 0.17
	spawn_yaw = float(spawn.yaw)
	_build_stations(data.manifest.stations)
	_build_lighting()
	_prepare_materials()
	_load_meshes(index.base_glb, true)
	_build_seam_deck()
	for chunk: Dictionary in index.chunks:
		var landmark: bool = chunk.id == "landmarks"
		_load_meshes(chunk.file, false, landmark)
		if not landmark:
			loaded_chunks += 1
	_build_parked_cars.call_deferred()
	_build_sea()
	if DisplayServer.get_name() != "headless":
		_build_streetscape.call_deferred()
	if local_probes_enabled():
		var center := Vector3(106.29, height_at(106.29, 154.71), 154.71)
		for station: Vector3 in [spawn_position, center, terminals[1].at]:
			var probe := ReflectionProbe.new()
			probe.position = station + Vector3.UP * 4.0
			probe.size = Vector3(68.0, 20.0, 74.0)
			probe.max_distance = 82.0
			probe.box_projection = true
			probe.update_mode = ReflectionProbe.UPDATE_ONCE
			probe.intensity = 0.0
			add_child(probe)
			_probes.append(probe)
	update_streaming(spawn_position)

func local_probes_enabled() -> bool:
	# 4.7.2 的 Forward+ 反射图集退出时遗留纹理。默认使用天空反射和既有湿夜 SSR。
	return DisplayServer.get_name() != "headless" and OS.get_cmdline_user_args().has("--monterey-local-probes")

func _json(id: String) -> Dictionary:
	var text := FileAccess.get_file_as_string("res://assets/monterey/data/%s.json" % id)
	return JSON.parse_string(text)

func _point(values: Array) -> Vector3:
	return Vector3(values[0], values[1], values[2])

func _key(at: Vector3) -> Vector2i:
	return Vector2i(floori(at.x / CELL), floori(at.z / CELL))

func _build_roads(data: Dictionary) -> void:
	road_controls = data.signals
	intersections = data.intersections
	var stops: Array[Vector3] = []
	var vertices: Dictionary = {}
	var endpoints: Array[Dictionary] = []
	var network_nodes: Dictionary = {}
	for junction: Dictionary in intersections:
		var at := _point(junction.pos)
		network_nodes[_junction_key(at)] = {"id": junction.id, "at": at, "signal": false, "crossings": false}
	for control: Dictionary in road_controls:
		if control.kind == "stop":
			stops.append(_point(control.pos))
			continue
		if control.kind not in ["traffic_signals", "crossing"]:
			continue
		var at := _point(control.pos)
		var best := 12.0 ** 2
		var selected: Dictionary = {}
		for junction: Dictionary in network_nodes.values():
			var distance: float = junction.at.distance_squared_to(at)
			if distance < best:
				best = distance
				selected = junction
		if not selected.is_empty():
			if control.kind == "traffic_signals":
				selected.signal = true
			selected.crossings = true

	for source: Dictionary in data.roads:
		var points := PackedVector3Array()
		for value: Array in source.points:
			points.append(_point(value))
		if points.size() < 2:
			continue
		var road := {"id": source.id, "name": source.name, "title": source.name, "points": points,
			"width": float(source.width), "dirt": false, "closed": false, "oneway": bool(source.oneway),
			"regional": true, "gis": true, "category": "arterial" if source.is_cannery_corridor else "city", "joins": []}
		routes.append(road)
		for end: int in [0, points.size() - 1]:
			var toward := points[1 if end == 0 else end - 1]
			endpoints.append({"road": road, "at": points[end], "inward": (toward - points[end]).slide(Vector3.UP).normalized(),
				"node": _network_node(network_nodes, points[end]), "speed": source.speed_limit_kph, "start": end == 0})
		var anchors := PackedInt32Array([0])
		for sample in points.size():
			var at := points[sample]
			var key := _junction_key(at)
			if not vertices.has(key):
				vertices[key] = []
			vertices[key].append([road, at])
			if sample > 0 and (sample == points.size() - 1 or network_nodes.has(key)):
				anchors.append(sample)
			if sample > 0:
				_index_span(points[sample - 1], at, road.width * 0.5)
		for anchor in range(1, anchors.size()):
			var first := anchors[anchor - 1]
			var last := anchors[anchor]
			var path := points.slice(first, last + 1)
			var lane_count := maxi(1, int(source.lanes))
			var per_side := lane_count if road.oneway else maxi(1, lane_count / 2)
			segments.append({"id": "%s/%d" % [road.id, anchor], "points": path, "width": road.width,
				"gis": true, "label": road.name,
				"from": _network_node(network_nodes, path[0]), "to": _network_node(network_nodes, path[-1]),
				"lanes_forward": per_side, "lanes_reverse": 0 if road.oneway else per_side,
				"lane_width": clampf(road.width / float(per_side * (1 if road.oneway else 2)), 2.4, 3.65),
				"sidewalks": bool(source.is_cannery_corridor), "sidewalk_width": 1.65,
				"surface_offset": 0.02, "sidewalk_offset": 0.16, "speed_kph": source.speed_limit_kph})
	for entries: Array in vertices.values():
		for first in entries.size():
			for second in range(first + 1, entries.size()):
				var a: Array = entries[first]
				var b: Array = entries[second]
				if a[0].id != b[0].id and a[1].distance_to(b[1]) < 1.0:
					a[0].joins.append({"road": b[0].id, "at": a[1]})
	_join_compiled_seams(endpoints)
	add_child(town_traffic)
	town_traffic.start({"segments": segments, "junctions": network_nodes.values(), "stops": stops, "gis": true}, self)

func _join_compiled_seams(endpoints: Array[Dictionary]) -> void:
	# GIS 过滤后，同名街道有不足五米的断口。仅补齐相向端点。
	for first in endpoints.size():
		var start := endpoints[first]
		for second in range(first + 1, endpoints.size()):
			var finish := endpoints[second]
			if start.road.id == finish.road.id or start.road.name != finish.road.name \
					or start.node == finish.node:
				continue
			var at: Vector3 = start.at
			var end: Vector3 = finish.at
			var span := end - at
			var axis := span.slide(Vector3.UP).normalized()
			if span.length_squared() > 25.0 or start.inward.dot(axis) > -0.72 or finish.inward.dot(axis) < 0.72:
				continue
			var forward: bool = (not start.road.oneway or not start.start) and (not finish.road.oneway or finish.start)
			var reverse: bool = (not finish.road.oneway or not finish.start) and (not start.road.oneway or start.start)
			var width := minf(start.road.width, finish.road.width)
			_index_span(at, end, width * 0.5)
			_road_seams.append({"first": at, "last": end, "width": width})
			if forward:
				start.road.joins.append({"road": finish.road.id, "at": at, "other_at": end, "directed": not reverse})
			elif reverse:
				finish.road.joins.append({"road": start.road.id, "at": end, "other_at": at, "directed": true})
			if forward or reverse:
				segments.append({"id": "monterey_seam_%d_%d" % [first, second], "points": PackedVector3Array([at, end]),
					"width": width, "from": start.node, "to": finish.node, "seam": true,
					"lanes_forward": int(forward), "lanes_reverse": int(reverse),
					"lane_width": width * 0.5, "surface_offset": 0.02, "speed_kph": minf(start.speed, finish.speed)})

func _build_seam_deck() -> void:
	if _road_seams.is_empty():
		return
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for seam: Dictionary in _road_seams:
		var first: Vector3 = seam.first + Vector3.UP * 0.019
		var last: Vector3 = seam.last + Vector3.UP * 0.019
		var right: Vector3 = (last - first).slide(Vector3.UP).normalized().cross(Vector3.UP) * (seam.width * 0.5)
		for vertex: Vector3 in [first - right, last + right, first + right, first - right, last - right, last + right]:
			surface.set_uv(Vector2(vertex.x, vertex.z))
			surface.add_vertex(vertex)
	surface.generate_normals()
	surface.generate_tangents()
	var deck := MeshInstance3D.new()
	deck.name = "MontereyRoadSeams"
	deck.mesh = surface.commit()
	deck.material_override = _materials["monterey_asphalt"]
	deck.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(deck)

func _junction_key(at: Vector3) -> Vector3i:
	return Vector3i((at * 2.0).round())

func _network_node(nodes: Dictionary, at: Vector3) -> String:
	var key := _junction_key(at)
	if not nodes.has(key):
		nodes[key] = {"id": str(key), "at": at, "signal": false, "crossings": false}
	return nodes[key].id

func _index_span(first: Vector3, last: Vector3, half_width: float) -> void:
	var span := Vector2(last.x - first.x, last.z - first.z)
	if span.length_squared() < 0.0001:
		return
	var extent := Vector3(half_width + 4.0, 0.0, half_width + 4.0)
	var low := _key(first.min(last) - extent)
	var high := _key(first.max(last) + extent)
	var edge := [first, last, span, 1.0 / span.length_squared(), half_width]
	for x in range(low.x, high.x + 1):
		for z in range(low.y, high.y + 1):
			var key := Vector2i(x, z)
			if not _road_cells.has(key):
				_road_cells[key] = []
			_road_cells[key].append(edge)

func _road_sample(at: Vector3) -> Vector4:
	var best := INF
	var answer := Vector4(0.0, 0.0, 0.0, INF)
	for edge: Array in _road_cells.get(_key(at), []):
		var first: Vector3 = edge[0]
		var span: Vector2 = edge[2]
		var offset := Vector2(at.x - first.x, at.z - first.z)
		var ratio := clampf(offset.dot(span) * float(edge[3]), 0.0, 1.0)
		var square := (offset - span * ratio).length_squared()
		if square < best:
			best = square
			var center := first.lerp(edge[1], ratio)
			answer = Vector4(center.x, center.y + 0.02, center.z, sqrt(square) - float(edge[4]))
	return answer

func _height_grid(x: float, z: float) -> float:
	var at := ((Vector2(x, z) - _grid_origin) / _grid_step).clamp(Vector2.ZERO, Vector2(_grid_size - Vector2i.ONE))
	var cell := Vector2i(at.floor()).min(_grid_size - Vector2i(2, 2))
	var fraction := at - Vector2(cell)
	var row := cell.y * _grid_size.x + cell.x
	return lerpf(lerpf(_grid[row], _grid[row + 1], fraction.x),
		lerpf(_grid[row + _grid_size.x], _grid[row + _grid_size.x + 1], fraction.x), fraction.y)

func height_at(x: float, z: float) -> float:
	return _height_grid(x, z)

func surface_at(at: Vector3) -> String:
	var edge := _road_sample(at).w
	return "铺装路面" if edge <= 0.15 else ("砂石路肩" if edge < 2.5 else "海岸草坡")

func outside_world(at: Vector3) -> bool:
	var flat := Vector2(at.x, at.z)
	if at.y < -3.0 or not bounds.grow(-3.0).has_point(flat):
		return true
	for polygon in land_polygons:
		if Geometry2D.is_point_in_polygon(flat, polygon):
			return false
	# 保留沿海道路及路肩，避免 GIS 岸线与道路边界的小幅偏差触发复位。
	return _road_sample(at).w > 2.5

func region_name(at: Vector3) -> String:
	return "Wave St 海湾高地" if at.y > 12.0 else "Monterey · Cannery Row"

func get_spawn_transform() -> Transform3D:
	return Transform3D(Basis(Vector3.UP, spawn_yaw), spawn_position)

func road_recovery(at: Vector3, forward: Vector3) -> Transform3D:
	var best := INF
	var position := spawn_position
	var yaw := spawn_yaw
	var recovery_bounds := bounds.grow(-6.0)
	var query := Vector2(at.x, at.z).clamp(recovery_bounds.position, recovery_bounds.end)
	for road: Dictionary in routes:
		var points: PackedVector3Array = road.points
		for index in range(1, points.size()):
			var first := points[index - 1]
			var last := points[index]
			var projected := Geometry3D.get_closest_point_to_segment(Vector3(query.x, 0.0, query.y),
				Vector3(first.x, 0.0, first.z), Vector3(last.x, 0.0, last.z))
			var flat := Vector2(projected.x, projected.z)
			if not recovery_bounds.has_point(flat):
				continue
			var distance := query.distance_squared_to(flat)
			if distance >= best:
				continue
			best = distance
			var direction := (last - first).slide(Vector3.UP).normalized()
			if direction.dot(forward) < 0.0 and not road.oneway:
				direction = -direction
			position = Vector3(projected.x, height_at(projected.x, projected.z) + 0.17, projected.z)
			yaw = atan2(-direction.x, -direction.z)
	return Transform3D(Basis(Vector3.UP, yaw), position)

func nearest_index(points: PackedVector3Array, at: Vector2) -> int:
	var index := 0
	var best := INF
	for sample in points.size():
		var distance := at.distance_squared_to(Vector2(points[sample].x, points[sample].z))
		if distance < best:
			index = sample
			best = distance
	return index

func _build_stations(stations: Array) -> void:
	for source: Dictionary in stations:
		var at := _point(source.pos)
		var recovery := road_recovery(at, -get_spawn_transform().basis.z)
		var center := recovery.origin
		var berth := center + recovery.basis.x * 1.45
		berth.y = height_at(berth.x, berth.z) + 0.02
		terminals.append({"id": source.id, "title": source.name, "short": source.name, "city_id": "monterey",
			"job_kind": "depot", "at": berth, "yaw": recovery.basis.get_euler().y})

func _prepare_materials() -> void:
	for key: String in TEXTURES:
		var folder := "res://assets/monterey/textures/%s/%s_" % [key, key]
		var color := load(folder + "diff.jpg") as Texture2D
		var normal := load(folder + "nor.jpg") as Texture2D
		var rough := load(folder + "rough.jpg") as Texture2D
		if key == "asphalt":
			var paving := ShaderMaterial.new()
			paving.shader = Paving
			paving.set_shader_parameter("pavement", color)
			paving.set_shader_parameter("pavement_normal", normal)
			paving.set_shader_parameter("pavement_roughness", rough)
			_materials["monterey_asphalt"] = paving
			continue
		var material := StandardMaterial3D.new()
		material.albedo_texture = color
		material.normal_enabled = true
		material.normal_texture = normal
		material.normal_scale = 0.62
		material.roughness_texture = rough
		material.roughness = 0.9
		material.uv1_scale = Vector3.ONE * (3.0 if key == "coastal_rock" else 1.8)
		if key == "metal_roof":
			material.metallic = 0.55
		_materials["monterey_" + key] = material
	var variants := {
		"brick_warm": ["brick", "#e3a78b"], "stucco_ochre": ["stucco", "#e7bd86"],
		"wood_blue": ["wood_siding", "#729cac"], "door_wood": ["wood_siding", "#9a684b"],
	}
	for key: String in variants:
		var variant: Array = variants[key]
		var material := _materials["monterey_" + variant[0]].duplicate() as StandardMaterial3D
		material.albedo_color = Color(variant[1])
		_materials["monterey_" + key] = material
	var markings := {"mark_white": "#dedbd0", "mark_yellow": "#c5a44a"}
	for key: String in markings:
		var finish := StandardMaterial3D.new()
		finish.albedo_color = Color(markings[key])
		finish.roughness = .85
		_materials["monterey_" + key] = finish
	var glass := _finish("#42545d", .20, .48)
	_materials["monterey_window_glass"] = glass
	var finishes := {"awning_navy": "#293e56", "awning_burgundy": "#65343b",
		"awning_forest": "#334c3d", "signboard": "#73513c"}
	for key: String in finishes:
		var finish := StandardMaterial3D.new()
		finish.albedo_color = Color(finishes[key])
		finish.roughness = 0.87
		_materials["monterey_" + key] = finish
	for slot: String in ["monterey_storefront_glass", "monterey_upper_window"]:
		var window := ShaderMaterial.new()
		window.shader = WindowInterior
		window.set_shader_parameter("retail", float(slot == "monterey_storefront_glass"))
		_windows.append(window)
		_materials[slot] = window
	_materials["monterey_window_warm"] = _windows[1]
	_paver = _finish("#c6bbac", .74)
	_paver.albedo_texture = load("res://assets/monterey/textures/paver/paver_diff.png")
	_paver.normal_enabled = true
	_paver.normal_texture = load("res://assets/monterey/textures/paver/paver_nor.png")
	_paver.roughness_texture = load("res://assets/monterey/textures/paver/paver_rough.png")
	_paver.normal_scale = .48
	_materials["monterey_sidewalk_paver"] = _paver
	var plinth := _materials["monterey_brick"].duplicate() as StandardMaterial3D
	plinth.albedo_color = Color("#938478")
	plinth.uv1_scale = Vector3.ONE * 1.9
	_materials["monterey_stone_plinth"] = plinth
	_materials["monterey_trim_dark"] = _finish("#414641", .46, .68)
	_sign = ShaderMaterial.new()
	_sign.shader = SignLightbox
	_sign.set_shader_parameter("atlas", load("res://assets/monterey/textures/signs/signboard_atlas.png"))
	_sign.set_shader_parameter("emissive_mask", load("res://assets/monterey/textures/signs/signboard_emissive.png"))
	_materials["monterey_sign_lightbox"] = _sign
	_neon = _finish("#e6b579", .27, .22)
	_neon.emission_enabled = true
	_neon.emission = Color("#ffbb67")
	_neon.emission_energy_multiplier = .3
	_materials["monterey_neon_arch"] = _neon
	if OS.get_cmdline_user_args().has("--monterey-clay"):
		_clay = _finish("#cfc9be", .85)

func _finish(tint: String, roughness: float, metallic := 0.0) -> StandardMaterial3D:
	var finish := StandardMaterial3D.new()
	finish.albedo_color = Color(tint)
	finish.roughness = roughness
	finish.metallic = metallic
	return finish

func _load_meshes(path: String, base: bool, landmark := false) -> void:
	var scene := (load(path) as PackedScene).instantiate()
	add_child(scene)
	for mesh: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		var faces := PackedVector3Array()
		var drive_surface := base and mesh.name == &"MontereyDriveSurface"
		if drive_surface:
			mesh.hide()
		elif base:
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for surface in mesh.mesh.get_surface_count():
			var source := mesh.mesh.surface_get_material(surface)
			var name_key := source.resource_name if source != null else ""
			if _materials.has(name_key):
				mesh.set_surface_override_material(surface, _materials[name_key])
			var wall := not base and (name_key in WALL_FINISHES or (landmark and name_key == "monterey_trim_dark"))
			if not drive_surface and not wall:
				continue
			var arrays := mesh.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var indices = arrays[Mesh.ARRAY_INDEX]
			if indices == null or indices.is_empty():
				faces.append_array(vertices)
			else:
				for index: int in indices:
					faces.append(vertices[index])
		if not faces.is_empty():
			var body := StaticBody3D.new()
			var contact := CollisionShape3D.new()
			var shape := ConcavePolygonShape3D.new()
			shape.backface_collision = not drive_surface
			shape.set_faces(faces)
			contact.shape = shape
			body.name = "Roadbed" if base else "BuildingWalls"
			body.collision_layer = 1
			body.collision_mask = 0
			if not base:
				body.add_to_group("large_building")
			body.add_child(contact)
			mesh.add_child(body)
		if not base:
			if _clay != null:
				mesh.material_override = _clay
			mesh.lod_bias = .65
			_chunks.append(mesh)

func _build_parked_cars() -> void:
	var size := Vector3(1.78, 1.30, 4.48)
	var box := BoxShape3D.new()
	box.size = size
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.collision_mask = 1
	var space := get_world_3d().direct_space_state
	var sedan := TrafficArt.TRAFFIC_MODELS[0].instantiate()
	var shell := (sedan.find_child("Shell", true, false) as MeshInstance3D)
	var wheels := (sedan.find_child("DistantWheels", true, false) as MeshInstance3D)
	var placed: Array[Vector3] = []
	for route: Dictionary in routes:
		if route.name != "Cannery Row" or route.width < 6.7:
			continue
		var path := TrafficArt.Network.Path.new(route.points)
		for station in range(8, int(path.length) - 8, 7):
			if placed.size() >= 12:
				break
			var center := path.sample(station)
			var tangent := path.direction(station, 2.4).slide(Vector3.UP).normalized()
			if tangent.is_zero_approx():
				continue
			var right := tangent.cross(Vector3.UP)
			for side: float in [1.0, -1.0]:
				var at := center + right * side * (float(route.width) * .5 + 2.25)
				at.y = height_at(at.x, at.z)
				if _parking_clear(at, tangent, right, placed):
					var basis := Basis.looking_at(tangent * side)
					query.transform = Transform3D(basis, at + Vector3.UP * .87)
					if not space.intersect_shape(query, 1).is_empty():
						continue
					var body := StaticBody3D.new()
					body.collision_mask = 0
					body.transform = Transform3D(basis, at)
					body.add_to_group("monterey_parked_car")
					var collider := CollisionShape3D.new()
					collider.shape = box
					collider.position.y = .87
					body.add_child(collider)
					for source: MeshInstance3D in [shell, wheels]:
						var part := MeshInstance3D.new()
						part.mesh = source.mesh
						part.visibility_range_end = 165.0
						body.add_child(part)
					add_child(body)
					placed.append(at)
					break
	sedan.free()

func _parking_clear(at: Vector3, tangent: Vector3, right: Vector3, placed: Array[Vector3]) -> bool:
	if at.y < 1.0 or outside_world(at):
		return false
	for other: Vector3 in placed:
		if other.distance_squared_to(at) < 22.0 ** 2:
			return false
	for station: Dictionary in terminals:
		if at.distance_squared_to(station.at) < 11.0 ** 2:
			return false
	for junction: Dictionary in intersections:
		if at.distance_squared_to(_point(junction.pos)) < 13.0 ** 2:
			return false
	for along: float in [-2.24, 0.0, 2.24]:
		for across: float in [-1.04, 0.0, 1.04]:
			var edge := at + tangent * along + right * across
			if _road_sample(edge).w < .5 or absf(height_at(edge.x, edge.z) - at.y) > .24:
				return false
	return true

func update_streaming(at: Vector3) -> void:
	var flat := Vector2(at.x, at.z)
	if flat.distance_squared_to(_last_stream) < 24.0 ** 2:
		return
	_last_stream = flat
	for chunk: MeshInstance3D in _chunks:
		var box := chunk.global_transform * chunk.get_aabb()
		chunk.visible = box.grow(235.0).has_point(at)
		chunk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if box.grow(92.0).has_point(at) \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_update_lamps(at)

func weather_surface_materials() -> Array[ShaderMaterial]:
	return [_materials["monterey_asphalt"] as ShaderMaterial]

func _build_lighting() -> void:
	var world_environment := WorldEnvironment.new()
	var environment := Environment.new()
	var sky := Sky.new()
	var panorama := PanoramaSkyMaterial.new()
	panorama.panorama = preload("res://assets/surfaces/coast_sky.hdr")
	sky.sky_material = panorama
	environment.sky = sky
	environment.background_mode = Environment.BG_SKY
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	environment.tonemap_agx_white = 12.0
	environment.ssao_enabled = true
	environment.ssao_radius = 0.48
	environment.ssao_intensity = 1.15
	environment.ssr_max_steps = 32
	environment.ssr_depth_tolerance = 0.26
	environment.fog_enabled = true
	environment.fog_density = 0.00045
	environment.glow_enabled = true
	environment.glow_intensity = 0.12
	world_environment.environment = environment
	add_child(world_environment)
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 92.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	add_child(sun)

func _build_sea() -> void:
	var mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(7200.0, 7200.0)
	mesh.mesh = plane
	mesh.position.y = 0.25
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sea = ShaderMaterial.new()
	_sea.shader = Ocean
	_sea.render_priority = -4
	var noise := FastNoiseLite.new()
	noise.frequency = 0.035
	var normal := NoiseTexture2D.new()
	normal.width = 256
	normal.height = 256
	normal.seamless = true
	normal.as_normal_map = true
	normal.bump_strength = 12.0
	normal.noise = noise
	_sea.set_shader_parameter("ripple_normal", normal)
	mesh.material_override = _sea
	add_child(mesh)

func _build_streetscape() -> void:
	_build_street_lights()
	_build_street_trees()
	_build_shore_detail()
	set_night_level(maxf(_night, 0.0))

func _street_layout(spacing: float, offset: float, radius: float, stagger: float) -> Array[Transform3D]:
	var poses: Array[Transform3D] = []
	var positions := PackedVector3Array()
	for road: Dictionary in routes:
		if road.name not in STREET_NAMES:
			continue
		var path := TrafficArt.Network.Path.new(road.points)
		for side: float in [-1.0, 1.0]:
			var station := 3.5 + stagger + (spacing * .35 if side > 0.0 else 0.0)
			while station < path.length - 2.0:
				var center := path.sample(station)
				var direction := path.direction(station).slide(Vector3.UP).normalized()
				station += spacing
				if direction.is_zero_approx():
					continue
				var outward := direction.cross(Vector3.UP) * side
				var at: Vector3 = center + outward * (float(road.width) * .5 + offset)
				at.y = height_at(at.x, at.z)
				if not _prop_clear(at, radius, positions, spacing * .65, 6.3):
					continue
				var start := Vector3(center.x, at.y + .7, center.z) + outward * float(road.width) * .5
				var ray := PhysicsRayQueryParameters3D.create(start, at + outward * radius + Vector3.UP * .7, 1)
				if not get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
					continue
				positions.append(at)
				poses.append(Transform3D(Basis.looking_at(direction * side), at + Vector3.UP * .07))
	return poses

func _prop_clear(at: Vector3, radius: float, occupied: PackedVector3Array,
		spacing: float, junction_distance: float) -> bool:
	if at.y <= .66 or outside_world(at) or _road_sample(at).w < radius + .16:
		return false
	for station: Dictionary in terminals:
		if station.at.distance_squared_to(at) < 7.5 ** 2:
			return false
	for junction: Dictionary in intersections:
		if _point(junction.pos).distance_squared_to(at) < junction_distance ** 2:
			return false
	for point: Vector3 in occupied:
		if point.distance_squared_to(at) < spacing ** 2:
			return false
	var shape := BoxShape3D.new()
	shape.size = Vector3(radius * 2.0, 2.1, radius * 2.0)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.collision_mask = 1
	query.transform.origin = at + Vector3.UP * 1.22
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()

func _build_street_lights() -> void:
	var metal := _finish("#343b36", .42, .62)
	_lamp_glass = StandardMaterial3D.new()
	_lamp_glass.albedo_color = Color("#ecd8b9")
	_lamp_glass.emission_enabled = true
	_lamp_glass.emission = Color("#ffb25e")
	var pole := CylinderMesh.new()
	pole.height = 3.9
	pole.bottom_radius = .105
	pole.top_radius = .047
	pole.radial_segments = 8
	pole.material = metal
	var base := CylinderMesh.new()
	base.height = .62
	base.bottom_radius = .225
	base.top_radius = .14
	base.radial_segments = 10
	base.material = metal
	var arm := TorusMesh.new()
	arm.inner_radius = .21
	arm.outer_radius = .29
	arm.rings = 10
	arm.ring_segments = 6
	arm.material = metal
	var lens := SphereMesh.new()
	lens.radius = .205
	lens.height = .41
	lens.radial_segments = 10
	lens.rings = 5
	lens.material = _lamp_glass
	var layout := _street_layout(22.0, 1.07, .24, 0.0)
	var columns: Array[Transform3D] = []
	var feet: Array[Transform3D] = []
	var arms: Array[Transform3D] = []
	var globes: Array[Transform3D] = []
	for pose: Transform3D in layout:
		_lamp_sites.append(pose.origin + Vector3.UP * 3.9)
		_street_sites.append(pose.origin)
		columns.append(pose.translated_local(Vector3.UP * 1.95))
		feet.append(pose.translated_local(Vector3.UP * .31))
		globes.append(pose.translated_local(Vector3.UP * 4.08))
		for side: float in [-1.0, 1.0]:
			arms.append(pose * Transform3D(Basis(Vector3.RIGHT, PI * .5), Vector3(.26 * side, 3.55, 0)))
			globes.append(pose.translated_local(Vector3(.52 * side, 3.81, 0)))
	_batch_props("LampColumn", pole, columns, 210.0)
	_batch_props("LampBase", base, feet, 210.0)
	_batch_props("LampArm", arm, arms, 210.0)
	_batch_props("LampGlobe", lens, globes, 210.0)
	for index in 4:
		var lamp := SpotLight3D.new()
		lamp.rotation.x = -PI * .5
		lamp.spot_angle = 57.0
		lamp.spot_range = 16.0
		lamp.light_color = Color("#ffd4a2")
		lamp.light_energy = 2.4 * maxf(_night, 0.0)
		lamp.hide()
		add_child(lamp)
		_lamps.append(lamp)
	_update_lamps(Vector3(_last_stream.x, 0.0, _last_stream.y))

func _build_shore_detail() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 17403
	var positions := PackedVector3Array()
	var trees: Array[Transform3D] = []
	var bushes: Array[Transform3D] = []
	var rocks: Array[Transform3D] = []
	var candidates: Array[Vector2] = []
	var center := Vector2(spawn_position.x, spawn_position.z)
	var waterfront := Rect2(center - Vector2.ONE * 90.0, Vector2.ONE * 180.0)
	for row in range(-6, 7):
		for column in range(-6, 7):
			candidates.append(center + Vector2(column * 14.0 + rng.randf_range(-3.0, 3.0),
				row * 14.0 + rng.randf_range(-3.0, 3.0)))
	var outer: Array[Vector2] = []
	for row in range(-20, 21):
		for column in range(-20, 21):
			var flat := Vector2(column * 24.0 + rng.randf_range(-8.0, 8.0), row * 24.0 + rng.randf_range(-8.0, 8.0))
			if not waterfront.has_point(flat):
				outer.append(flat)
	for index in range(outer.size() - 1, 0, -1):
		var swap := rng.randi_range(0, index)
		var point := outer[index]
		outer[index] = outer[swap]
		outer[swap] = point
	candidates.append_array(outer)
	for flat: Vector2 in candidates:
		if positions.size() >= 192:
			break
		var at := Vector3(flat.x, height_at(flat.x, flat.y), flat.y)
		if at.y < 1.0 or absf(at.x) + absf(at.z) > 790.0 \
				or not _prop_clear(at, 1.6, _street_sites, 5.5, 9.0):
			continue
		var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 70.0, at + Vector3.UP * .25, 1)
		if not get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
			continue
		var selection := rng.randf()
		var scale := rng.randf_range(.37, .62)
		var pose := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * scale), at)
		var group := rocks if selection < .18 else (bushes if selection < .47 else trees)
		group.append(pose)
		positions.append(at)
	shore_prop_count = positions.size()
	_batch_scene("SlopeTree", preload("res://assets/environment/island_tree_ride.scn"), trees, 175.0)
	_batch_scene("SlopeShrub", preload("res://assets/environment/wild_rooibos_bush.glb"), bushes, 105.0)
	_batch_scene("SlopeRock", preload("res://assets/environment/coast_rocks_01.glb"), rocks, 125.0)

func _build_street_trees() -> void:
	var trees: Array[Transform3D] = []
	var beds: Array[Transform3D] = []
	var tree_sites := _street_layout(13.5, 1.74, .59, 3.9)
	# 以核心街区为中心分配树池配额，避免 GIS 的道路顺序耗尽近街名额。
	tree_sites.sort_custom(func(first: Transform3D, second: Transform3D) -> bool:
		return first.origin.distance_squared_to(spawn_position) < second.origin.distance_squared_to(spawn_position))
	for pose: Transform3D in tree_sites:
		if beds.size() >= 84:
			break
		if not _prop_clear(pose.origin, .59, _street_sites, 2.4, 6.3):
			continue
		_street_sites.append(pose.origin)
		beds.append(pose)
		var size := .57 + .09 * sin(float(beds.size()) * 1.29)
		trees.append(Transform3D(Basis(Vector3.UP, float(beds.size()) * 1.67).scaled(Vector3.ONE * size),
			pose.origin + Vector3.UP * .12))
	street_tree_count = trees.size()
	_batch_scene("StreetTree", preload("res://assets/environment/island_tree_ride.scn"), trees, 185.0)
	var stone: Material = _materials["monterey_stone_plinth"]
	_box_batch("TreeBed", Vector3(1.15, .18, 1.15), Vector3.UP * .09, stone, beds)
	_box_batch("TreeSoil", Vector3(.96, .035, .96), Vector3.UP * .175, _finish("#51443b", .98), beds)
	var benches: Array[Transform3D] = []
	var planters: Array[Transform3D] = []
	for pose: Transform3D in _street_layout(33.0, 1.71, .77, 8.1):
		if not _prop_clear(pose.origin, .77, _street_sites, 2.7, 7.6):
			continue
		_street_sites.append(pose.origin)
		if (benches.size() + planters.size()) % 3 == 2:
			planters.append(pose)
		else:
			benches.append(pose)
	var wood := _finish("#805d41", .76)
	var iron: Material = _materials["monterey_trim_dark"]
	_box_batch("BenchSeat", Vector3(.43, .08, 1.46), Vector3.UP * .45, wood, benches)
	_box_batch("BenchBack", Vector3(.055, .31, 1.48), Vector3(.20, .66, 0), wood, benches)
	for side: float in [-1.0, 1.0]:
		_box_batch("BenchLeg", Vector3(.37, .44, .10), Vector3(0, .22, .55 * side), iron, benches)
	_box_batch("Planter", Vector3(.63, .39, 1.25), Vector3.UP * .20, stone, planters)
	var foliage: Array[Transform3D] = []
	for pose: Transform3D in planters:
		foliage.append(Transform3D(pose.basis.scaled(Vector3.ONE * .27), pose.origin + Vector3.UP * .34))
	_batch_scene("PlanterLeaves", preload("res://assets/environment/wild_rooibos_bush.glb"), foliage, 125.0)

func _box_batch(label: String, size: Vector3, offset: Vector3, material: Material, poses: Array[Transform3D]) -> void:
	var box := BoxMesh.new()
	box.size = size
	box.material = material
	var parts: Array[Transform3D] = []
	for pose: Transform3D in poses:
		parts.append(pose.translated_local(offset))
	_batch_props(label, box, parts, 155.0)

func _batch_scene(label: String, scene: PackedScene, poses: Array[Transform3D], distance: float) -> void:
	if poses.is_empty():
		return
	var source := scene.instantiate() as Node3D
	var meshes := source.find_children("*", "MeshInstance3D", true, false)
	if source is MeshInstance3D:
		meshes.append(source)
	for part: MeshInstance3D in meshes:
		var transform := part.transform
		var parent := part.get_parent() as Node3D
		while parent != null:
			transform = parent.transform * transform
			parent = parent.get_parent() as Node3D
		var parts: Array[Transform3D] = []
		for pose: Transform3D in poses:
			parts.append(pose * transform)
		_batch_props(label, part.mesh, parts, distance, part.material_override)
	source.free()

func _batch_props(label: String, mesh: Mesh, poses: Array[Transform3D], distance: float, material: Material = null) -> void:
	var cells: Dictionary[Vector2i, Array] = {}
	for pose: Transform3D in poses:
		var cell := Vector2i((Vector2(pose.origin.x, pose.origin.z) / 96.0).floor())
		if not cells.has(cell):
			cells[cell] = []
		cells[cell].append(pose)
	for cell: Vector2i in cells:
		var origin := Vector3(cell.x * 96.0 + 48.0, 0.0, cell.y * 96.0 + 48.0)
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = mesh
		multimesh.instance_count = cells[cell].size()
		for index in multimesh.instance_count:
			var pose: Transform3D = cells[cell][index]
			pose.origin -= origin
			multimesh.set_instance_transform(index, pose)
		var batch := MultiMeshInstance3D.new()
		batch.name = label
		batch.multimesh = multimesh
		batch.material_override = material
		batch.visibility_range_end = distance
		batch.visibility_range_end_margin = 22.0
		batch.lod_bias = .6
		batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		batch.position = origin
		add_child(batch, true)

func _update_lamps(at: Vector3) -> void:
	if _lamps.is_empty():
		return
	var nearby := Array(_lamp_sites)
	nearby.sort_custom(func(first: Vector3, second: Vector3) -> bool:
		return first.distance_squared_to(at) < second.distance_squared_to(at))
	for index in _lamps.size():
		var lamp := _lamps[index]
		lamp.visible = _night > .02 and index < nearby.size() and nearby[index].distance_squared_to(at) < 58.0 ** 2
		if lamp.visible:
			lamp.position = nearby[index]

func set_night_level(level: float) -> void:
	if is_equal_approx(level, _night):
		return
	_night = level
	for window: ShaderMaterial in _windows:
		window.set_shader_parameter("night_level", level)
	_paver.roughness = lerpf(.74, .42, level)
	_update_shop_lights()
	if _lamp_glass != null:
		_lamp_glass.emission_energy_multiplier = 2.1 * level
	for lamp: SpotLight3D in _lamps:
		lamp.light_energy = 2.4 * level
	_update_lamps(Vector3(_last_stream.x, 0.0, _last_stream.y))

func set_fixture_preset(preset: int) -> void:
	_fixture_preset = preset
	_update_shop_lights()

func _update_shop_lights() -> void:
	if _fixture_preset >= 0:
		_sign.set_shader_parameter("energy", [.2, .95, 1.85][_fixture_preset])
		_neon.emission_energy_multiplier = [.3, 1.4, 2.4][_fixture_preset]
	else:
		_sign.set_shader_parameter("energy", lerpf(.2, 1.85, _night))
		_neon.emission_energy_multiplier = lerpf(.3, 2.4, _night)

func set_sea_sun_direction(direction: Vector3) -> void:
	_sea.set_shader_parameter("sea_sun_direction", direction)

func refresh_reflections() -> void:
	if _probes.is_empty():
		return
	_probe_revision += 1
	var revision := _probe_revision
	for probe: ReflectionProbe in _probes:
		probe.intensity = 0.0
		probe.update_mode = ReflectionProbe.UPDATE_ONCE
	for probe: ReflectionProbe in _probes:
		# 先让新天空进入辐照缓存，再逐个更新探针。
		for frame in 12:
			await RenderingServer.frame_post_draw
		if revision != _probe_revision or not is_instance_valid(probe):
			return
		probe.update_mode = ReflectionProbe.UPDATE_ALWAYS
		for frame in 7:
			await RenderingServer.frame_post_draw
		if revision != _probe_revision or not is_instance_valid(probe):
			return
		probe.update_mode = ReflectionProbe.UPDATE_ONCE
		probe.intensity = 0.76
