extends Node3D

const Traffic = preload("res://scripts/coast_traffic.gd")
const TrafficArt = preload("res://scripts/regional_traffic_art.gd")
const Paving = preload("res://assets/monterey/monterey_asphalt.gdshader")
const Ground = preload("res://assets/monterey/monterey_ground.gdshader")
const Ocean = preload("res://assets/coast/ocean.gdshader")
const WindowInterior = preload("res://assets/monterey/monterey_window.gdshader")
const SignLightbox = preload("res://assets/monterey/monterey_sign_lightbox.gdshader")
const WATERFRONT_STREETS := ["Cannery Row", "Ocean View Boulevard"]
const STREET_NAMES := ["Cannery Row", "Wave Street", "Foam Street", "Ocean View Boulevard",
	"Lighthouse Avenue", "Prescott Avenue", "Hoffman Avenue", "Central Avenue",
	"David Avenue", "Eardley Avenue", "Dewey Street", "Sloat Avenue"]
const LANDMARKS := [
	["aquarium_entrance", "蒙特雷湾水族馆 · 主入口", "Cannery Row", Vector2(-112, -155)],
	["cannery_arch", "Cannery Row · 罐头厂主街拱门", "Cannery Row", Vector2(5, 9)],
	["san_carlos_beach", "圣卡洛斯海滩 · 北侧骑行入口", "Cannery Row", Vector2(330, 626)],
	["ocean_view_turn", "Ocean View Blvd · 观海弯", "Ocean View Boulevard", Vector2(-261, -227)],
	["lighthouse_market", "Lighthouse Ave · 沿街市集", "Lighthouse Avenue", Vector2(-142, 252)],
	["pacific_grove_bluffs", "Pacific Grove · 海崖高地", "Ocean View Boulevard", Vector2(-526, -434)],
	["wave_arts", "Wave St · 艺术街区", "Wave Street", Vector2(-106, 3)],
	["foam_cafe", "Foam St · 咖啡角", "Foam Street", Vector2(-178, 47)],
	["central_park", "Central Ave · 公园高地", "Central Avenue", Vector2(-566, -293)],
]
const TEXTURES := ["asphalt", "brick", "wood_siding", "concrete", "metal_roof", "stucco", "roof_tiles", "coastal_rock"]
const CELL := 24.0
const EDGE_PIXEL := 2.0
const SEA_LEVEL := .25
const SEA_WIDTH := 10000.0
const HORIZON_FAR := 9000.0
const HORIZON_RINGS := [0.0, 8.0, 24.0, 52.0, 96.0, 164.0, 272.0, 420.0, 620.0,
	860.0, 1120.0, 1440.0, 1810.0, 2230.0, 2690.0, 3190.0, 3690.0, 4200.0]
const LAMP_RANGE := 78.0
const LAMP_ENERGY := 6.2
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
		_update_boundary_visibility()

	func _update_boundary_visibility() -> void:
		var visible_area: Rect2 = _world.bounds.grow(-5.0)
		# 保留循环路网，只隐藏已经驶过实景收口的交通模型。
		for car in regional._cars:
			var position: Vector3 = car.body.position
			var show_car := visible_area.has_point(Vector2(position.x, position.z))
			if car.body.visible != show_car:
				car.body.visible = show_car

var mainland: Node3D:
	get: return self
var regional: Node3D:
	get: return self
var town_traffic := TrafficAdapter.new()
var world_life: Node3D
var routes: Array[Dictionary] = []
var segments: Array[Dictionary] = []
var terminals: Array[Dictionary] = []
var landmarks: Array[Dictionary] = []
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
var _lamp_aim: Dictionary[Vector3, Basis] = {}
var _street_sites := PackedVector3Array()
var _last_rider := Vector3.ZERO
var _lamp_anchor := Vector3.INF
var _environment: Environment
var _terrain_mesh: MeshInstance3D
var _horizon_lights: MultiMeshInstance3D
var _boundary_ends: Array[Dictionary] = []
var _horizon_fog_density := .76
var _fog_inputs: Array = []
var _building_edges: PackedByteArray
var _edge_size: Vector2i
var _scenery_sites: Array[Dictionary] = []
var _floating_batches: Array[Dictionary] = []
var _scenery_time := 0.0
var _animation_debt := 0.0
var street_tree_count := 0
var shore_prop_count := 0
var shore_rock_count := 0
var cafe_count := 0
var railing_count := 0
var yacht_count := 0
var gull_count := 0
var street_tree_roads: Dictionary = {}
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
	_edge_size = Vector2i((bounds.size / EDGE_PIXEL).ceil())
	_building_edges.resize(_edge_size.x * _edge_size.y)
	_load_meshes(index.base_glb, true)
	_build_seam_deck()
	for chunk: Dictionary in index.chunks:
		var landmark: bool = chunk.id == "landmarks"
		_load_meshes(chunk.file, false, landmark)
		if not landmark:
			loaded_chunks += 1
	_finish_ground_edges()
	_build_landmarks()
	_build_horizon_backdrop()
	_build_boundary_terminators()
	_build_parked_cars.call_deferred()
	_build_sea()
	_configure_horizon_camera.call_deferred()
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
	var extent := Vector3(half_width + 14.0, 0.0, half_width + 14.0)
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

func _build_landmarks() -> void:
	# 海滩延伸到可骑边界之外，快旅停在 Cannery Row 的北侧进场路段。
	var clearance := BoxShape3D.new()
	clearance.size = Vector3(1.55, 2.05, 4.1)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = clearance
	query.collision_mask = 1
	var space := get_world_3d().direct_space_state
	for site: Array in LANDMARKS:
		var anchor: Vector2 = site[3]
		var best := 39.0 ** 2
		var place := {}
		for road: Dictionary in routes:
			if road.name != site[2]:
				continue
			var path := TrafficArt.Network.Path.new(road.points)
			for distance in range(4, int(path.length) - 4, 2):
				var at := path.sample(distance)
				var score := anchor.distance_squared_to(Vector2(at.x, at.z))
				if score >= best or not bounds.grow(-8.0).has_point(Vector2(at.x, at.z)):
					continue
				at.y = height_at(at.x, at.z)
				if at.y <= 1.0 or outside_world(at):
					continue
				var forward := path.direction(distance, 2.5).slide(Vector3.UP).normalized()
				if not road.oneway and forward.dot(-get_spawn_transform().basis.z) < 0.0:
					forward = -forward
				var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 2.5, at - Vector3.UP * .5, 1)
				var floor_hit := space.intersect_ray(ray)
				if floor_hit.is_empty() or floor_hit.collider.name != &"Roadbed" \
						or floor_hit.normal.y < .92 or absf(floor_hit.position.y - at.y) > .12:
					continue
				var facing := Basis.looking_at(forward)
				query.transform = Transform3D(facing, at + Vector3.UP * 1.23)
				if not space.intersect_shape(query, 1).is_empty():
					continue
				best = score
				place = {"id": "monterey_" + site[0], "title": site[1], "at": at,
					"yaw": facing.get_euler().y, "hint": "沿 %s 抵达。可导航或快速旅行。" % road.name}
		if not place.is_empty():
			landmarks.append(place)

func _prepare_materials() -> void:
	for key: String in TEXTURES:
		var folder := "res://assets/monterey/textures/%s/%s_" % [key, key]
		var color := load(folder + "diff.jpg") as Texture2D
		var normal := load(folder + "nor.jpg") as Texture2D
		var rough := load(folder + "rough.jpg") as Texture2D
		if key == "coastal_rock":
			var ground := ShaderMaterial.new()
			ground.shader = Ground
			ground.set_shader_parameter("cliff", color)
			ground.set_shader_parameter("cliff_normal", normal)
			ground.set_shader_parameter("turf", preload("res://assets/coast/ground0_albedo.png"))
			ground.set_shader_parameter("turf_normal", preload("res://assets/coast/ground0_normal.png"))
			ground.set_shader_parameter("shingle", preload("res://assets/coast/ground1_albedo.png"))
			ground.set_shader_parameter("paving", preload("res://assets/monterey/textures/concrete/concrete_diff.jpg"))
			ground.set_shader_parameter("paving_normal", preload("res://assets/monterey/textures/concrete/concrete_nor.jpg"))
			_materials["monterey_coastal_rock"] = ground
			continue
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
		material.uv1_scale = Vector3.ONE * 1.8
		if key == "metal_roof":
			material.albedo_color = Color("#7c8791")
			material.metallic = .64
			material.roughness = .54
			material.roughness_texture = null
		elif key == "roof_tiles":
			material.albedo_color = Color("#b47d64")
			material.roughness = .78
		elif key == "concrete":
			var flat_roof := material.duplicate() as StandardMaterial3D
			flat_roof.albedo_color = Color("#8a8c87")
			flat_roof.roughness = .83
			_materials["monterey_flat_roof"] = flat_roof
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
		if base and mesh.name == &"MontereyTerrain":
			_terrain_mesh = mesh
		elif base and mesh.name == &"MontereyRoads":
			_clip_visual_road_bounds(mesh, bounds)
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
			if name_key == "monterey_concrete" and not base and not landmark:
				mesh.set_surface_override_material(surface, _materials["monterey_flat_roof"])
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
			if not base:
				_mark_ground_edges(faces, mesh.global_transform)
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

func _mark_ground_edges(faces: PackedVector3Array, transform: Transform3D) -> void:
	for index in range(0, faces.size(), 3):
		var first := transform * faces[index]
		var second := transform * faces[index + 1]
		var third := transform * faces[index + 2]
		var normal := (second - first).cross(third - first).normalized()
		if absf(normal.y) >= .35:
			continue
		var low := (Vector2(minf(first.x, minf(second.x, third.x)), minf(first.z, minf(second.z, third.z))) - bounds.position) / EDGE_PIXEL
		var high := (Vector2(maxf(first.x, maxf(second.x, third.x)), maxf(first.z, maxf(second.z, third.z))) - bounds.position) / EDGE_PIXEL
		var from := Vector2i(low.floor()).max(Vector2i.ZERO)
		var to := Vector2i(high.floor()).min(_edge_size - Vector2i.ONE)
		var corners := PackedVector2Array([Vector2(first.x, first.z), Vector2(second.x, second.z), Vector2(third.x, third.z)])
		for row in range(from.y, to.y + 1):
			for column in range(from.x, to.x + 1):
				var pixel := bounds.position + (Vector2(column, row) + Vector2(.5, .5)) * EDGE_PIXEL
				for side in 3:
					if pixel.distance_squared_to(Geometry2D.get_closest_point_to_segment(pixel,
							corners[side], corners[(side + 1) % 3])) <= 1.35 ** 2:
						_building_edges[row * _edge_size.x + column] = 255
						break

func _finish_ground_edges() -> void:
	var expanded := _building_edges.duplicate()
	for row in _edge_size.y:
		for column in _edge_size.x:
			if _building_edges[row * _edge_size.x + column] == 0:
				continue
			for other_row in range(maxi(0, row - 2), mini(_edge_size.y, row + 3)):
				for other_column in range(maxi(0, column - 2), mini(_edge_size.x, column + 3)):
					var distance := Vector2(other_column - column, other_row - row).length()
					var index := other_row * _edge_size.x + other_column
					expanded[index] = maxi(expanded[index], roundi(255.0 * maxf(0.0, 1.0 - distance * .39)))
	var image := Image.create_from_data(_edge_size.x, _edge_size.y, false, Image.FORMAT_R8, expanded)
	image.generate_mipmaps()
	var ground: ShaderMaterial = _materials["monterey_coastal_rock"]
	ground.set_shader_parameter("building_edges", ImageTexture.create_from_image(image))
	ground.set_shader_parameter("edge_bounds", Vector4(bounds.position.x, bounds.position.y, bounds.size.x, bounds.size.y))
	_building_edges.clear()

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
	_last_rider = at
	if _night > .02 and at.distance_squared_to(_lamp_anchor) >= 2.0 ** 2:
		_update_lamps(at)
	var flat := Vector2(at.x, at.z)
	if flat.distance_squared_to(_last_stream) < 24.0 ** 2:
		return
	_last_stream = flat
	for chunk: MeshInstance3D in _chunks:
		var box := chunk.global_transform * chunk.get_aabb()
		chunk.visible = box.grow(235.0).has_point(at)
		chunk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if box.grow(92.0).has_point(at) \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
func weather_surface_materials() -> Array[ShaderMaterial]:
	return [_materials["monterey_asphalt"] as ShaderMaterial, _materials["monterey_coastal_rock"] as ShaderMaterial]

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
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_density = 0.00045
	environment.fog_depth_begin = 550.0
	environment.fog_depth_end = 4450.0
	environment.fog_depth_curve = .72
	environment.fog_aerial_perspective = .82
	environment.glow_enabled = true
	environment.glow_intensity = 0.12
	world_environment.environment = environment
	_environment = environment
	add_child(world_environment)
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 92.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	add_child(sun)

func _build_sea() -> void:
	var mesh := MeshInstance3D.new()
	mesh.name = "MontereyBay"
	# 近岸保留折射与浪花，外海共面承接至十公里边缘。
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * SEA_WIDTH
	mesh.mesh = plane
	mesh.position = Vector3(bounds.get_center().x, SEA_LEVEL, bounds.get_center().y)
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sea = ShaderMaterial.new()
	# 屏幕折射只保留在近岸，远处连续淡入同一片外海。
	var shader := Shader.new()
	const FRAGMENT_START := "vec2 p = world_pos.xz;\n\tfloat depth"
	const FRAGMENT_END := "SPECULAR = 0.6;\n\tALPHA = 1.0;"
	var source := Ocean.code.replace(FRAGMENT_START, """
		vec2 p = world_pos.xz;
		float fetch_range = length(p - CAMERA_POSITION_WORLD.xz);
		float distance_blend = smoothstep(575.0, 1990.0, fetch_range);
		vec3 mirror = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
		float grazing = pow(1.0 - max(dot(NORMAL, VIEW), 0.0), 5.0);
		vec3 far_water = mix(vec3(.019, .069, .121), vec3(.245, .369, .424),
			grazing * (1.0 - max(mirror.y, 0.0) * .23));
		far_water *= mix(vec3(1.0), vec3(.20, .27, .37), night_reflection);
		ALBEDO = vec3(0.0);
		EMISSION = far_water;
		ROUGHNESS = .27;
		SPECULAR = 0.0;
		if (distance_blend < .999) {
		float depth""")
	source = source.replace(FRAGMENT_END, """
		SPECULAR = 0.6;
		ALBEDO *= 1.0 - distance_blend;
		EMISSION = mix(EMISSION, far_water, distance_blend);
		NORMAL_MAP_DEPTH = 1.0 - distance_blend;
		SPECULAR *= 1.0 - distance_blend;
		}
		ALPHA = 1.0;""")
	shader.code = source
	_sea.shader = shader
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

func _build_horizon_backdrop() -> void:
	var source := _terrain_mesh.mesh.surface_get_arrays(0)
	var samples: PackedVector3Array = source[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = source[Mesh.ARRAY_NORMAL]
	# 取烘焙地形的真实边界高度及法线，连上同一条网格边。
	var edge := {}
	var inner := {}
	var step := _grid_step
	var border := bounds.grow(-step)
	for index in samples.size():
		var point := _terrain_mesh.global_transform * samples[index]
		var flat := Vector2(point.x, point.z)
		if _boundary_distance(flat, bounds) < .02:
			edge[Vector2i((flat / step).round())] = [point, _terrain_mesh.global_basis * normals[index]]
		elif _boundary_distance(flat, border) < .02:
			inner[Vector2i((flat / step).round())] = point.y
	var perimeter := PackedVector2Array()
	for side in outline.size():
		var first := outline[side]
		var last := outline[(side + 1) % outline.size()]
		var count := roundi(first.distance_to(last) / step)
		for index in count:
			perimeter.append(first.lerp(last, float(index) / count))
	var ring_size := perimeter.size()
	var vertices := PackedVector3Array()
	vertices.resize(ring_size * HORIZON_RINGS.size())
	var faces := PackedInt32Array()
	var center := bounds.get_center()
	var relief := FastNoiseLite.new()
	relief.seed = 52068
	relief.frequency = .0038
	relief.fractal_octaves = 3
	var light_sites: Array[Transform3D] = []
	for column in ring_size:
		var flat := perimeter[column]
		var direction := (flat - center).normalized()
		var key := Vector2i((flat / step).round())
		var seam: Vector3 = edge[key][0]
		var beside := flat.clamp(border.position, border.end)
		var slope := clampf((seam.y - float(inner[Vector2i((beside / step).round())])) / step, -.24, .21)
		var angle := direction.angle()
		var reach := 3510.0 + 480.0 * sin(angle * 3.0 + .8) + 175.0 * sin(angle * 7.0)
		for row in HORIZON_RINGS.size():
			var distance: float = HORIZON_RINGS[row]
			var at := flat + direction * distance
			var coast := smoothstep(12.0, 48.0, seam.y + 10.0)
			var headland := smoothstep(-.12, .35, direction.dot(Vector2(-.78, .63)))
			headland *= 1.0 - smoothstep(.11, .53, direction.x)
			var across_bay := smoothstep(.55, .95, -direction.y) * (1.0 - smoothstep(.34, .79, direction.x))
			var noise := relief.get_noise_2dv(at)
			var ridge := _horizon_ridge(distance / reach, noise, angle)
			var west_south := headland * ridge * lerpf(.66, 1.0, coast)
			var north := across_bay * (71.0 + 96.0 * (noise * .5 + .5)) \
				* exp(-pow((distance / reach - .78 + noise * .07) / .17, 2.0)) \
				* smoothstep(.29, .57, distance / reach)
			var inland := minf(maxf(west_south, north) - 8.0, 209.0)
			var near_height := seam.y + slope * distance * exp(-distance / 36.0)
			var height := lerpf(near_height, inland, smoothstep(20.0, 330.0, distance))
			height = lerpf(height, -18.0, smoothstep(.91, 1.10, distance / reach))
			vertices[row * ring_size + column] = Vector3(at.x, height, at.y)
			if row in [11, 13, 14] and column % 23 == (row * 7) % 23 and height > 2.0 and height < 43.0:
				var placement := Vector3(at.x, height + 2.2, at.y)
				light_sites.append(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * (1.55 + absf(noise))), placement))
	for row in range(1, HORIZON_RINGS.size()):
		for column in ring_size:
			var after := (column + 1) % ring_size
			var first := (row - 1) * ring_size + column
			var next := row * ring_size + column
			var inner_next := (row - 1) * ring_size + after
			var outer_next := row * ring_size + after
			faces.append_array(PackedInt32Array([first, next, inner_next, inner_next, next, outer_next]))
	var averaged := PackedVector3Array()
	averaged.resize(vertices.size())
	for index in range(0, faces.size(), 3):
		var first := faces[index]
		var second := faces[index + 1]
		var third := faces[index + 2]
		var normal := (vertices[third] - vertices[first]).cross(vertices[second] - vertices[first]).normalized()
		averaged[first] += normal
		averaged[second] += normal
		averaged[third] += normal
	for index in averaged.size():
		averaged[index] = edge[Vector2i((perimeter[index] / step).round())][1] if index < ring_size \
			else averaged[index].normalized()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = averaged
	arrays[Mesh.ARRAY_INDEX] = faces
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var backdrop := MeshInstance3D.new()
	backdrop.name = "MontereyHorizonBackdrop"
	backdrop.mesh = mesh
	backdrop.material_override = _materials["monterey_coastal_rock"]
	backdrop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	backdrop.set_instance_shader_parameter("horizon_surface", true)
	add_child(backdrop)
	_build_horizon_lights(light_sites)

func _horizon_ridge(along: float, noise: float, angle: float) -> float:
	var folded := along + noise * .12 + sin(angle * 9.0) * .041
	var foothills := 61.0 * exp(-pow((folded - .16) / .16, 2.0))
	var ridge := 113.0 * exp(-pow((folded - .43) / .138, 2.0))
	var farther := 172.0 * exp(-pow((folded - .71 + sin(angle * 13.0) * .034) / .167, 2.0))
	return (foothills + maxf(ridge, farther)) * (1.0 + noise * .57)

func _build_horizon_lights(poses: Array[Transform3D]) -> void:
	var light := SphereMesh.new()
	light.radial_segments = 5
	light.rings = 2
	var finish := _finish("#ffca87", 1.0)
	finish.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	finish.albedo_color = Color("#ffca87") * 4.0
	light.material = finish
	var instances := MultiMesh.new()
	instances.transform_format = MultiMesh.TRANSFORM_3D
	instances.mesh = light
	instances.instance_count = poses.size()
	for index in poses.size():
		instances.set_instance_transform(index, poses[index])
	_horizon_lights = MultiMeshInstance3D.new()
	_horizon_lights.name = "FarShoreLights"
	_horizon_lights.multimesh = instances
	_horizon_lights.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_horizon_lights.hide()
	add_child(_horizon_lights)

func _boundary_distance(at: Vector2, rectangle: Rect2) -> float:
	var offset := (at - rectangle.get_center()).abs() - rectangle.size * .5
	return absf(maxf(offset.x, offset.y))

func _clip_visual_road_bounds(instance: MeshInstance3D, rectangle: Rect2) -> void:
	# 裁掉越界三角形，跨边的顶点插值保留原路面材质与 UV。
	var original := instance.mesh
	var clipped := ArrayMesh.new()
	var transform := instance.global_transform
	var inverse := transform.affine_inverse()
	for surface in original.get_surface_count():
		var arrays := original.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var source_faces: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var points := PackedVector3Array()
		points.resize(vertices.size())
		for index in vertices.size():
			points[index] = transform * vertices[index]
		var planes := [Plane(Vector3.RIGHT, rectangle.position.x), Plane(Vector3.LEFT, -rectangle.end.x),
			Plane(Vector3.BACK, rectangle.position.y), Plane(Vector3.FORWARD, -rectangle.end.y)]
		var indices := PackedInt32Array()
		var outcodes := PackedByteArray()
		outcodes.resize(points.size())
		for index in points.size():
			var code := 0
			for plane in planes.size():
				if planes[plane].distance_to(points[index]) < 0.0:
					code |= 1 << plane
			outcodes[index] = code
		var appended: Array[Dictionary] = []
		for start in range(0, source_faces.size(), 3):
			var first := source_faces[start]
			var next := source_faces[start + 1]
			var last := source_faces[start + 2]
			if (outcodes[first] & outcodes[next] & outcodes[last]) != 0:
				continue
			if (outcodes[first] | outcodes[next] | outcodes[last]) == 0:
				indices.append(first)
				indices.append(next)
				indices.append(last)
				continue
			var polygon: Array[Dictionary] = [
				{"at": points[first], "blend": Vector3(1, 0, 0)},
				{"at": points[next], "blend": Vector3(0, 1, 0)},
				{"at": points[last], "blend": Vector3(0, 0, 1)},
			]
			for plane: Plane in planes:
				polygon = _clip_road_polygon(polygon, plane)
				if polygon.size() < 3:
					break
			if polygon.size() < 3:
				continue
			var base := vertices.size() + appended.size()
			for vertex: Dictionary in polygon:
				vertex.source = Vector3i(first, next, last)
				appended.append(vertex)
			for index in range(1, polygon.size() - 1):
				indices.append_array(PackedInt32Array([base, base + index, base + index + 1]))
		if indices.is_empty():
			continue
		for index in vertices.size():
			if outcodes[index] != 0:
				var point := points[index]
				point.x = clampf(point.x, rectangle.position.x, rectangle.end.x)
				point.z = clampf(point.z, rectangle.position.y, rectangle.end.y)
				vertices[index] = inverse * point
		for vertex: Dictionary in appended:
			vertices.append(inverse * Vector3(vertex.at))
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_INDEX] = indices
		for attribute: int in [Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]:
			var buffer = arrays[attribute]
			if buffer == null or buffer.is_empty():
				continue
			var stride := 4 if attribute == Mesh.ARRAY_TANGENT else 1
			for vertex: Dictionary in appended:
				var source: Vector3i = vertex.source
				var blend: Vector3 = vertex.blend
				for component in stride:
					buffer.append(buffer[source.x * stride + component] * blend.x \
						+ buffer[source.y * stride + component] * blend.y + buffer[source.z * stride + component] * blend.z)
			arrays[attribute] = buffer
		clipped.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		clipped.surface_set_material(clipped.get_surface_count() - 1, original.surface_get_material(surface))
	instance.mesh = clipped

func _clip_road_polygon(polygon: Array[Dictionary], plane: Plane) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var previous := polygon.back() as Dictionary
	var previous_depth := plane.distance_to(previous.at)
	for vertex: Dictionary in polygon:
		var depth := plane.distance_to(vertex.at)
		if (depth >= 0.0) != (previous_depth >= 0.0):
			var alpha := previous_depth / (previous_depth - depth)
			result.append({"at": Vector3(previous.at).lerp(vertex.at, alpha),
				"blend": Vector3(previous.blend).lerp(vertex.blend, alpha)})
		if depth >= 0.0:
			result.append(vertex)
		previous = vertex
		previous_depth = depth
	return result

func _boundary_road_ends() -> Array[Dictionary]:
	var ends: Array[Dictionary] = []
	var traffic_graph := town_traffic.regional.graph
	var safe := bounds.grow(-5.0)
	for road: Dictionary in routes:
		var points: PackedVector3Array = road.points
		for side in [-1, 1]:
			var first := points.size() - 1 if side < 0 else 0
			var outer := first
			while outer >= 0 and outer < points.size() \
					and not safe.has_point(Vector2(points[outer].x, points[outer].z)):
				outer += side
			if outer < 0 or outer >= points.size():
				continue
			var approaching := points[outer]
			var outside := points[outer - side] if outer != first else points[first]
			var direction := (outside - approaching).slide(Vector3.UP).normalized() if outer != first \
				else (approaching - points[first + side]).slide(Vector3.UP).normalized()
			var at := approaching
			if outer != first:
				var edges := [safe.position, Vector2(safe.end.x, safe.position.y), safe.end, Vector2(safe.position.x, safe.end.y)]
				for edge in edges.size():
					var clipped: Variant = Geometry2D.segment_intersects_segment(Vector2(approaching.x, approaching.z),
						Vector2(outside.x, outside.z), edges[edge], edges[(edge + 1) % edges.size()])
					if clipped != null:
						at = Vector3(clipped.x, 0.0, clipped.y)
						break
			elif _boundary_distance(Vector2(at.x, at.z), bounds) > 24.0 \
					or not road.joins.filter(func(join: Dictionary) -> bool: return at.distance_squared_to(join.at) < 25.0).is_empty():
				continue
			if direction.is_zero_approx():
				continue
			at.y = height_at(at.x, at.z)
			if at.y < 1.0 or outside_world(at):
				continue
			var special := false
			for terminal: Dictionary in terminals + landmarks:
				if (at - Vector3(terminal.at)).slide(Vector3.UP).length_squared() < 9.0 ** 2:
					special = true
					break
			if special:
				continue
			# 同一路段若承载循环车流，仅摆放路肩标识，净空由原路网保留。
			var crosses_cycle := false
			for lane in traffic_graph.lanes:
				var entry = traffic_graph.roads[lane.first.road]
				if not lane.in_cycle or not entry.id.begins_with(road.id + "/"):
					continue
				var lane_points: PackedVector3Array = lane.path.points
				for index in range(1, lane_points.size()):
					var closest := Geometry3D.get_closest_point_to_segment(at, lane_points[index - 1], lane_points[index])
					if (at - closest).slide(Vector3.UP).length_squared() < (float(road.width) * .5 + .8) ** 2:
						crosses_cycle = true
						break
				if crosses_cycle:
					break
			var duplicate := ends.any(func(other: Dictionary) -> bool:
				return at.distance_squared_to(other.at) < (maxf(road.width, other.width) * .67) ** 2)
			if not duplicate:
				ends.append({"at": at, "forward": direction, "width": road.width, "road": road.id,
					"points": points, "shoulder_only": crosses_cycle})
	return ends

func _build_boundary_terminators() -> void:
	_boundary_ends = _boundary_road_ends()
	var posts: Array[Transform3D] = []
	var boards: Array[Transform3D] = []
	var signs: Array[Transform3D] = []
	var hedges: Array[Transform3D] = []
	var asphalt := SurfaceTool.new()
	asphalt.begin(Mesh.PRIMITIVE_TRIANGLES)
	for entry: Dictionary in _boundary_ends:
		var facing := Basis.looking_at(entry.forward)
		var width: float = entry.width
		var at: Vector3 = entry.at
		for side: float in [-1.0, 1.0]:
			var wing := at + facing.x * side * (width * .5 + .78)
			if entry.shoulder_only:
				boards.append(Transform3D(facing * Basis.from_scale(Vector3(1.8, 1, 1)), wing + Vector3.UP * .98))
			else:
				var foot := at + facing.x * side * (width * .39)
				foot.y = height_at(foot.x, foot.z)
				posts.append(Transform3D(facing, foot))
			wing.y = height_at(wing.x, wing.z)
			signs.append(Transform3D(facing, wing))
			for spread: float in [0.0, .86, 1.72, 2.58]:
				var plant := wing + facing.x * side * (spread + .49) + Vector3(entry.forward) * .78
				plant.y = _boundary_surface_height(plant)
				var scale := 1.10 + spread * .14
				hedges.append(Transform3D(Basis(Vector3.UP, spread + side).scaled(Vector3.ONE * scale), plant))
		if not entry.shoulder_only:
			_append_road_end_asphalt(asphalt, at, entry.forward, width, entry.points)
			var across := facing.x * width * .41
			var first := at - across
			var last := at + across
			var tilt := atan2(height_at(last.x, last.z) - height_at(first.x, first.z), across.length() * 2.0)
			var aligned := facing * Basis(Vector3.BACK, tilt) * Basis.from_scale(Vector3(width + .42, 1, 1))
			boards.append(Transform3D(aligned, at + Vector3.UP * .98))
			for fraction: float in [-.41, -.20, 0.0, .20, .41]:
				var plant := at + facing.x * width * fraction + Vector3(entry.forward) * 2.4
				plant.y = _boundary_surface_height(plant)
				hedges.append(Transform3D(Basis(Vector3.UP, fraction * TAU).scaled(Vector3.ONE * 1.21), plant))
	var timber := _finish("#67543d", .8)
	_box_batch("RoadEndSupport", Vector3(.13, 1.17, .13), Vector3.UP * .585, timber, posts)
	_box_batch("RoadEndMarkerPost", Vector3(.105, 1.59, .105), Vector3.UP * .795, timber, signs)
	var sign_face := SurfaceTool.new()
	sign_face.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side: float in [-1.0, 1.0]:
		var diamond := PackedVector3Array([Vector3(0, 1.84, .066 * side), Vector3(.285, 1.555, .066 * side),
			Vector3(0, 1.27, .066 * side), Vector3(-.285, 1.555, .066 * side)])
		_color_triangle(sign_face, diamond[0], diamond[1], diamond[2], Color("#f5b83d"))
		_color_triangle(sign_face, diamond[0], diamond[2], diamond[3], Color("#f5b83d"))
		var depth := .071 * side
		_color_triangle(sign_face, Vector3(-.117, 1.65, depth), Vector3(.117, 1.65, depth),
			Vector3(0.0, 1.42, depth), Color("#3b2919"))
	_batch_props("RoadEndMarker", _colored_mesh(sign_face, .62), signs, 220.0)
	var board := SurfaceTool.new()
	board.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side: float in [-1.0, 1.0]:
		for stripe in 28:
			var start := -.5 + float(stripe) / 28.0
			var finish := -.5 + float(stripe + 1) / 28.0
			var tint := Color("#eee9d8") if stripe % 2 == 0 else Color("#bd382c")
			var start_slant := sin(start * TAU) * .045
			var finish_slant := sin(finish * TAU) * .045
			var first := Vector3(start + start_slant, -.145, .061 * side)
			var second := Vector3(finish + finish_slant, -.145, .061 * side)
			var third := Vector3(finish - finish_slant, .145, .061 * side)
			var fourth := Vector3(start - start_slant, .145, .061 * side)
			if side < 0.0:
				_color_triangle(board, first, second, third, tint)
				_color_triangle(board, first, third, fourth, tint)
			else:
				_color_triangle(board, first, third, second, tint)
				_color_triangle(board, first, fourth, third, tint)
	var reflective := _colored_mesh(board, .29)
	var finish := reflective.surface_get_material(0) as StandardMaterial3D
	finish.metallic_specular = .72
	finish.emission_enabled = true
	finish.emission = Color("#f5ba78")
	finish.emission_energy_multiplier = .11
	_batch_props("RoadEndBarricade", reflective, boards, 245.0)
	_batch_scene("RoadEndHedge", preload("res://assets/environment/wild_rooibos_bush.glb"), hedges, 205.0)
	if _boundary_ends.any(func(entry: Dictionary) -> bool: return not entry.shoulder_only):
		asphalt.generate_normals()
		asphalt.set_material(_materials["monterey_asphalt"])
		var approach := MeshInstance3D.new()
		approach.name = "RoadEndAsphalt"
		approach.mesh = asphalt.commit()
		approach.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(approach)

func _append_road_end_asphalt(surface: SurfaceTool, at: Vector3, forward: Vector3, width: float,
		points: PackedVector3Array) -> void:
	var side := forward.cross(Vector3.UP)
	var path := TrafficArt.Network.Path.new(points)
	var closest := INF
	var station := 0.0
	var direction := 1.0
	for index in range(1, points.size()):
		var first := points[index - 1]
		var last := points[index]
		var segment := (last - first).slide(Vector3.UP)
		var fraction := clampf((at - first).dot(segment) / maxf(segment.length_squared(), .001), 0.0, 1.0)
		var distance := (at - first.lerp(last, fraction)).slide(Vector3.UP).length_squared()
		if distance < closest:
			closest = distance
			station = lerpf(path.meters[index - 1], path.meters[index], fraction)
			direction = 1.0 if forward.dot(segment) > 0.0 else -1.0
	var previous := PackedVector3Array()
	for step in range(-10, 2):
		var distance := float(step) * 2.0
		var origin := path.sample(station + direction * distance) if distance < 0.0 else at + forward * distance
		var across := width * .5 * smoothstep(-21.0, -13.0, distance)
		var row := PackedVector3Array()
		for fraction: float in [-1.0, -.5, 0.0, .5, 1.0]:
			var point := origin + side * fraction * across
			point.x = clampf(point.x, bounds.position.x, bounds.end.x)
			point.z = clampf(point.z, bounds.position.y, bounds.end.y)
			point.y = _boundary_surface_height(point) + .037
			row.append(point)
		if not previous.is_empty():
			for index in range(1, row.size()):
				for point: Vector3 in [previous[index - 1], row[index - 1], previous[index],
						previous[index], row[index - 1], row[index]]:
					surface.set_uv(Vector2(point.x, point.z) * .42)
					surface.add_vertex(point)
		previous = row

func _boundary_surface_height(point: Vector3) -> float:
	var visual_step := _grid_step
	var flat := Vector2(point.x, point.z)
	var patch := (flat / visual_step).floor() * visual_step
	var blend := (flat - patch) / visual_step
	var upper_left := height_at(patch.x, patch.y)
	var upper_right := height_at(patch.x + visual_step, patch.y)
	var lower_left := height_at(patch.x, patch.y + visual_step)
	var lower_right := height_at(patch.x + visual_step, patch.y + visual_step)
	var descending := lerpf(upper_left, lower_right, minf(blend.x, blend.y)) \
		+ (upper_right - upper_left) * maxf(0.0, blend.x - blend.y) \
		+ (lower_left - upper_left) * maxf(0.0, blend.y - blend.x)
	var ascending := upper_left + (upper_right - upper_left) * blend.x + (lower_left - upper_left) * blend.y
	ascending += (lower_right + upper_left - upper_right - lower_left) * maxf(0.0, blend.x + blend.y - 1.0)
	return maxf(height_at(point.x, point.z), maxf(ascending, descending) - .03)

func _build_streetscape() -> void:
	if not _lamps.is_empty():
		return
	_build_street_lights()
	_build_street_trees()
	_build_cafes()
	_build_railings()
	_build_shore_detail()
	_build_bay_life()
	set_night_level(maxf(_night, 0.0))

func _street_layout(spacing: float, offset: float, radius: float, stagger: float,
		street_names: Array = STREET_NAMES, clear_ray := true, road_sites: Dictionary = {}) -> Array[Transform3D]:
	var poses: Array[Transform3D] = []
	var positions := PackedVector3Array()
	for road: Dictionary in routes:
		if road.name not in street_names:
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
				if not _prop_clear(at, radius, positions, spacing * .53, 6.3):
					continue
				var start := Vector3(center.x, at.y + .7, center.z) + outward * float(road.width) * .5
				var ray := PhysicsRayQueryParameters3D.create(start, at + outward * radius + Vector3.UP * .7, 1)
				if clear_ray and not get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
					continue
				positions.append(at)
				var pose := Transform3D(Basis.looking_at(direction * side), at + Vector3.UP * .07)
				poses.append(pose)
				road_sites[pose.origin] = road.name
	return poses

func _road_edge_clearance(at: Vector3) -> float:
	var clearance := INF
	for edge: Array in _road_cells.get(_key(at), []):
		var first: Vector3 = edge[0]
		var span: Vector2 = edge[2]
		var offset := Vector2(at.x - first.x, at.z - first.z)
		var ratio := clampf(offset.dot(span) * float(edge[3]), 0.0, 1.0)
		clearance = minf(clearance, (offset - span * ratio).length() - float(edge[4]))
	return clearance

func _prop_clear(at: Vector3, radius: float, occupied: PackedVector3Array,
		spacing: float, junction_distance: float, offshore := false) -> bool:
	if not bounds.grow(-radius).has_point(Vector2(at.x, at.z)) or _road_edge_clearance(at) < radius + .16:
		return false
	if (at.y <= .60 or outside_world(at)) and not offshore:
		return false
	for station: Dictionary in terminals:
		var offset: Vector3 = station.at - at
		if offset.slide(Vector3.UP).length_squared() < (7.5 + radius) ** 2:
			return false
	for junction: Dictionary in intersections:
		if _point(junction.pos).distance_squared_to(at) < junction_distance ** 2:
			return false
	if _has_nearby_site(at, occupied, spacing):
		return false
	var shape := BoxShape3D.new()
	shape.size = Vector3(radius * 2.0, 2.1, radius * 2.0)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.collision_mask = 1
	query.transform.origin = at + Vector3.UP * 1.22
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()

func _has_nearby_site(at: Vector3, occupied: PackedVector3Array, spacing: float) -> bool:
	var limit := spacing * spacing
	for point: Vector3 in occupied:
		if point.distance_squared_to(at) < limit:
			return true
	return false

func _record_scenery(kind: String, at: Vector3, radius: float, size := 1.0) -> void:
	_scenery_sites.append({"kind": kind, "at": at, "radius": radius, "scale": size})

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
	var layout := _street_layout(12.5, 1.12, .25, 0.0, ["Cannery Row", "Wave Street", "Foam Street"])
	layout.append_array(_street_layout(21.0, 1.12, .25, 0.0, STREET_NAMES.slice(3)))
	var framework := SurfaceTool.new()
	framework.begin(Mesh.PRIMITIVE_TRIANGLES)
	framework.append_from(pole, 0, Transform3D(Basis.IDENTITY, Vector3.UP * 1.95))
	framework.append_from(base, 0, Transform3D(Basis.IDENTITY, Vector3.UP * .31))
	var lights := SurfaceTool.new()
	lights.begin(Mesh.PRIMITIVE_TRIANGLES)
	lights.append_from(lens, 0, Transform3D(Basis.IDENTITY, Vector3.UP * 4.08))
	for side: float in [-1.0, 1.0]:
		framework.append_from(arm, 0, Transform3D(Basis(Vector3.RIGHT, PI * .5), Vector3(.26 * side, 3.55, 0)))
		lights.append_from(lens, 0, Transform3D(Basis.IDENTITY, Vector3(.52 * side, 3.81, 0)))
	framework.set_material(metal)
	lights.set_material(_lamp_glass)
	for pose: Transform3D in layout:
		var site := pose.origin + Vector3.UP * 3.9
		_lamp_sites.append(site)
		_lamp_aim[site] = Basis.looking_at((Vector3.DOWN - pose.basis.x * .42).normalized(), pose.basis.z)
		_street_sites.append(pose.origin)
		_record_scenery("lamp", pose.origin, .25)
	_batch_props("LampColumn", framework.commit(), layout, 180.0)
	_batch_props("LampGlobe", lights.commit(), layout, 180.0)
	for index in 12:
		var lamp := SpotLight3D.new()
		lamp.rotation.x = -PI * .5
		lamp.spot_angle = 68.0
		lamp.spot_range = 24.0
		lamp.spot_attenuation = 1.12
		lamp.light_color = Color("#ffc985")
		lamp.light_energy = LAMP_ENERGY * maxf(_night, 0.0)
		lamp.shadow_enabled = false
		lamp.hide()
		add_child(lamp)
		_lamps.append(lamp)
	_update_lamps(_last_rider)

func _build_shore_detail() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 17403
	var positions := PackedVector3Array()
	var trees: Array[Transform3D] = []
	var bushes: Array[Transform3D] = []
	var rocks: Array[Transform3D] = []
	var boulders: Array[Transform3D] = []
	for line: PackedVector2Array in coastlines:
		for index in range(1, line.size()):
			var from := line[index - 1]
			var edge := line[index] - from
			var perpendicular := edge.normalized().orthogonal()
			for sample in range(0, int(edge.length()), 3):
				var flat := from + edge.normalized() * sample
				for offset: float in [0.0, 2.3, -2.3, 5.1, -5.1]:
					var point := flat + perpendicular * offset
					var at := Vector3(point.x, height_at(point.x, point.y), point.y)
					if at.y >= 5.5 or not _prop_clear(at, 1.7, positions, 5.9, 5.0):
						continue
					var boulder := positions.size() % 3 != 0
					var size := rng.randf_range(.79, 1.06)
					# 岸岩扫描覆盖整段海岸，压缩其水平尺度后再围绕落点旋转。
					var dimensions := (Vector3(1.42, 1.63, 1.42) if boulder else Vector3(.037, .90, .037)) * size
					var pose := Transform3D(Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(dimensions),
						at - Vector3.UP * .13)
					if boulder:
						boulders.append(pose)
					else:
						rocks.append(pose)
					positions.append(at)
					_record_scenery("shore_rock", at, 1.7)
					break
	shore_rock_count = positions.size()
	_batch_scene("ShoreRock", preload("res://assets/environment/coast_rocks_01.glb"), rocks, 185.0)
	_batch_scene("ShoreBoulder", preload("res://assets/environment/boulder_01.glb"), boulders, 175.0)
	var candidates: Array[Vector2] = []
	var center := Vector2(spawn_position.x, spawn_position.z)
	var waterfront := Rect2(center - Vector2.ONE * 135.0, Vector2.ONE * 270.0)
	for row in range(-12, 13):
		for column in range(-12, 13):
			candidates.append(center + Vector2(column * 11.0 + rng.randf_range(-3.0, 3.0),
				row * 11.0 + rng.randf_range(-3.0, 3.0)))
	var outer: Array[Vector2] = []
	for row in range(-35, 36):
		for column in range(-35, 36):
			var flat := Vector2(column * 14.75 + rng.randf_range(-5.7, 5.7), row * 14.75 + rng.randf_range(-5.7, 5.7))
			if not waterfront.has_point(flat):
				outer.append(flat)
	for index in range(outer.size() - 1, 0, -1):
		var swap := rng.randi_range(0, index)
		var point := outer[index]
		outer[index] = outer[swap]
		outer[swap] = point
	candidates.append_array(outer)
	for flat: Vector2 in candidates:
		if trees.size() + bushes.size() >= 386:
			break
		var at := Vector3(flat.x, height_at(flat.x, flat.y), flat.y)
		if at.y < 3.6 or absf(at.x) + absf(at.z) > 970.0 \
				or not _prop_clear(at, 2.35, _street_sites, 4.5, 8.0) \
				or not _prop_clear(at, 2.35, positions, 5.0, 8.0):
			continue
		var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 70.0, at + Vector3.UP * .25, 1)
		if not get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
			continue
		var tree := rng.randf() > .46
		var scale := rng.randf_range(.72, 1.10) if tree else rng.randf_range(.42, .86)
		var pose := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * scale), at)
		var group := trees if tree else bushes
		group.append(pose)
		positions.append(at)
		_record_scenery("park_tree" if tree else "park_shrub", at, 2.35)
	shore_prop_count = positions.size()
	_batch_scene("SlopeTree", preload("res://assets/environment/island_tree_ride.scn"), trees, 175.0)
	_batch_scene("SlopeShrub", preload("res://assets/environment/wild_rooibos_bush.glb"), bushes, 105.0)

func _build_street_trees() -> void:
	var trees: Array[Transform3D] = []
	var beds: Array[Transform3D] = []
	var roads := {}
	var tree_sites := _street_layout(10.0, 1.84, .82, 2.0, STREET_NAMES, true, roads)
	# 先让每条街取得基本配额，再把余量放在核心街区。
	tree_sites.sort_custom(func(first: Transform3D, second: Transform3D) -> bool:
		return first.origin.distance_squared_to(spawn_position) < second.origin.distance_squared_to(spawn_position))
	for quota: int in [9, 200]:
		for pose: Transform3D in tree_sites:
			if beds.size() >= 200:
				break
			var road: String = roads[pose.origin]
			if int(street_tree_roads.get(road, 0)) >= quota or not _prop_clear(pose.origin, .82, _street_sites, 2.65, 6.3):
				continue
			_street_sites.append(pose.origin)
			street_tree_roads[road] = int(street_tree_roads.get(road, 0)) + 1
			beds.append(pose)
			var size := 1.22 + .20 * sin(float(beds.size()) * 1.29)
			_record_scenery("street_tree", pose.origin, .82, size)
			trees.append(Transform3D(Basis(Vector3.UP, float(beds.size()) * 1.67).scaled(Vector3.ONE * size),
				pose.origin + Vector3.UP * .12))
	street_tree_count = trees.size()
	_batch_scene("StreetTree", preload("res://assets/environment/island_tree_ride.scn"), trees, 148.0, true)
	var stone: Material = _materials["monterey_stone_plinth"]
	_box_batch("TreeBed", Vector3(1.15, .18, 1.15), Vector3.UP * .09, stone, beds)
	_box_batch("TreeSoil", Vector3(.96, .035, .96), Vector3.UP * .175, _finish("#51443b", .98), beds)
	var benches: Array[Transform3D] = []
	var planters: Array[Transform3D] = []
	for pose: Transform3D in _street_layout(33.0, 1.71, .77, 8.1):
		if not _prop_clear(pose.origin, .77, _street_sites, 2.7, 7.6):
			continue
		_street_sites.append(pose.origin)
		_record_scenery("street_furniture", pose.origin, .77)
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

func _build_cafes() -> void:
	var palette := [Color("#c32932"), Color("#256c9f"), Color("#e3a62e")]
	var wood := _finish("#af7952", .75)
	var metal := _finish("#384446", .49, .45)
	var table := CylinderMesh.new()
	table.top_radius = .45
	table.bottom_radius = .45
	table.height = .08
	table.radial_segments = 12
	var tables: Array[Transform3D] = []
	var chairs: Array[Transform3D] = []
	var canopies := [[], [], []]
	for street: String in WATERFRONT_STREETS:
		var count := 0
		var candidates := _street_layout(12.0, 3.05, 1.56, .4, [street])
		candidates.append_array(_street_layout(13.0, 4.48, 1.56, 4.0, [street]))
		candidates.sort_custom(func(first: Transform3D, second: Transform3D) -> bool:
			return first.origin.distance_squared_to(spawn_position) < second.origin.distance_squared_to(spawn_position))
		for pose: Transform3D in candidates:
			if count >= 11:
				break
			if not _prop_clear(pose.origin, 1.56, _street_sites, 2.7, 6.0):
				continue
			var level := true
			for offset: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
				var foot := pose.origin + offset * 1.23
				if absf(height_at(foot.x, foot.z) - pose.origin.y) > .32:
					level = false
					break
			if not level:
				continue
			_street_sites.append(pose.origin)
			_record_scenery("cafe", pose.origin, 1.56)
			tables.append(pose)
			canopies[cafe_count % palette.size()].append(pose)
			for turn: float in [0.0, TAU / 3.0, TAU * 2.0 / 3.0]:
				chairs.append(pose * Transform3D(Basis(Vector3.UP, turn), Vector3.FORWARD.rotated(Vector3.UP, turn) * .91))
			count += 1
			cafe_count += 1
	table.material = wood
	var tops: Array[Transform3D] = []
	for pose: Transform3D in tables:
		tops.append(pose.translated_local(Vector3.UP * .75))
	_batch_props("CafeTable", table, tops, 142.0)
	_box_batch("CafeUmbrellaMast", Vector3(.065, 2.43, .065), Vector3.UP * 1.215, metal, tables)
	var chair := SurfaceTool.new()
	chair.begin(Mesh.PRIMITIVE_TRIANGLES)
	var box := BoxMesh.new()
	for part: Array in [[Vector3(.43, .08, .43), Vector3(0, .45, 0)],
			[Vector3(.43, .36, .065), Vector3(0, .70, -.18)],
			[Vector3(.38, .42, .042), Vector3(0, .21, -.16)],
			[Vector3(.38, .42, .042), Vector3(0, .21, .16)]]:
		box.size = part[0]
		chair.append_from(box, 0, Transform3D(Basis.IDENTITY, part[1]))
	chair.set_material(wood)
	_batch_props("CafeChair", chair.commit(), chairs, 142.0)
	for index in palette.size():
		var cloth := SurfaceTool.new()
		cloth.begin(Mesh.PRIMITIVE_TRIANGLES)
		for panel in 12:
			var first := Vector3(1.33, 2.09, 0).rotated(Vector3.UP, TAU * panel / 12.0)
			var last := Vector3(1.33, 2.09, 0).rotated(Vector3.UP, TAU * (panel + 1) / 12.0)
			var tint: Color = palette[index] if panel % 2 == 0 else Color("#f4e8d0")
			_color_triangle(cloth, Vector3.UP * 2.48, first, last, tint)
			_color_triangle(cloth, first, first - Vector3.UP * .13, last, tint)
			_color_triangle(cloth, last, first - Vector3.UP * .13, last - Vector3.UP * .13, tint)
		var poses: Array[Transform3D] = []
		poses.assign(canopies[index])
		_batch_props("CafeCanopy", _colored_mesh(cloth, .81), poses, 155.0)

func _build_railings() -> void:
	var timber := _finish("#806148", .86)
	var posts: Array[Transform3D] = []
	var rails: Array[Transform3D] = []
	var aligned := PackedVector3Array()
	for offset: float in [3.65, 5.75, 7.85]:
		for pose: Transform3D in _street_layout(4.35, offset, 2.08, .0, WATERFRONT_STREETS, false):
			var shore_side := false
			for reach: float in [24.0, 46.0, 68.0, 92.0]:
				var toward_water := pose.origin + pose.basis.x * reach
				if bounds.has_point(Vector2(toward_water.x, toward_water.z)) and _open_water(toward_water, 2.0):
					shore_side = true
					break
			if not shore_side or not _prop_clear(pose.origin, 2.08, _street_sites, 2.3, 5.7) \
					or _has_nearby_site(pose.origin, aligned, 3.85):
				continue
			var first := pose.origin + pose.basis.z * 1.94
			var last := pose.origin - pose.basis.z * 1.94
			first.y = height_at(first.x, first.z)
			last.y = height_at(last.x, last.z)
			if absf(first.y - last.y) > .75:
				continue
			_street_sites.append(pose.origin)
			aligned.append(pose.origin)
			_record_scenery("railing", pose.origin, 2.08)
			posts.append(Transform3D(pose.basis, first))
			posts.append(Transform3D(pose.basis, last))
			rails.append(Transform3D(Basis.looking_at((first - last).normalized()), (first + last) * .5))
	_batch_props("WaterfrontPost", _scenery_box(Vector3(.18, 1.19, .18), timber), _lift_poses(posts, .595), 178.0)
	_batch_props("WaterfrontRail", _scenery_box(Vector3(.11, .13, 3.98), timber), _lift_poses(rails, .53) + _lift_poses(rails, 1.02), 178.0)
	railing_count = rails.size()

func _scenery_box(size: Vector3, material: Material) -> BoxMesh:
	var box := BoxMesh.new()
	box.size = size
	box.material = material
	return box

func _lift_poses(poses: Array[Transform3D], height: float) -> Array[Transform3D]:
	var result: Array[Transform3D] = []
	for pose: Transform3D in poses:
		result.append(pose.translated_local(Vector3.UP * height))
	return result

func _build_bay_life() -> void:
	var boats: Array[Transform3D] = []
	var gulls: Array[Transform3D] = []
	var occupied := PackedVector3Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = 9813
	for flat: Vector2 in [Vector2(29, -103), Vector2(46, -83), Vector2(72, -66), Vector2(110, -39),
			Vector2(125, 27), Vector2(142, 5), Vector2(156, 48), Vector2(171, 83),
			Vector2(183, 122), Vector2(214, 156), Vector2(236, 218), Vector2(268, 272),
			Vector2(308, 395), Vector2(329, 427), Vector2(359, 500), Vector2(400, 540)]:
		var at := Vector3(flat.x, SEA_LEVEL, flat.y)
		if not _open_water(at, 4.2) or not _prop_clear(at, 4.2, occupied, 16.0, 5.0, true):
			continue
		occupied.append(at)
		_record_scenery("yacht", at, 4.2)
		boats.append(Transform3D(Basis(Vector3.UP, rng.randf_range(-.9, .9)).scaled(
			Vector3.ONE * rng.randf_range(.85, 1.12)), at))
		if boats.size() == 12:
			break
	yacht_count = boats.size()
	var boat := SurfaceTool.new()
	boat.begin(Mesh.PRIMITIVE_TRIANGLES)
	var deck := PackedVector3Array([Vector3(0, .49, -3.05), Vector3(-.86, .43, -.70),
		Vector3(-.69, .41, 2.21), Vector3(.69, .41, 2.21), Vector3(.86, .43, -.70)])
	for index in deck.size():
		var first := deck[index]
		var last := deck[(index + 1) % deck.size()]
		var keel := Vector3(.04, -.43, .16)
		_color_triangle(boat, first, last, keel, Color("#edece5"))
		_color_triangle(boat, last, first, Vector3(0, .41, .15), Color("#ab886a"))
	for side in 6:
		var first := Vector3.RIGHT.rotated(Vector3.UP, TAU * side / 6.0) * .047 + Vector3(0, .42, .06)
		var last := Vector3.RIGHT.rotated(Vector3.UP, TAU * (side + 1) / 6.0) * .047 + Vector3(0, .42, .06)
		var top := Vector3.UP * 6.08
		_color_triangle(boat, first, last, first + top, Color("#c4c2b6"))
		_color_triangle(boat, last, last + top, first + top, Color("#c4c2b6"))
	_color_triangle(boat, Vector3(0, 6.13, .09), Vector3(.25, 1.43, .10),
		Vector3(.63, 1.47, 2.37), Color("#faf5e5"))
	_color_triangle(boat, Vector3(0, 5.37, .04), Vector3(-.15, 1.61, -.14),
		Vector3(.07, .85, -2.64), Color("#fffdf5"))
	var gull := SurfaceTool.new()
	gull.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side: float in [-1.0, 1.0]:
		var shoulder := Vector3(.43 * side, .065, .03)
		var tip := Vector3(.76 * side, -.01, .26)
		_color_triangle(gull, Vector3(0, .02, -.24), shoulder, Vector3(0, -.026, .27), Color("#e2e1d8"))
		_color_triangle(gull, shoulder, tip, Vector3(.24 * side, -.01, .19), Color("#adb6bc"))
	for at: Vector3 in [Vector3(64, 12, -100), Vector3(134, 16, 8), Vector3(179, 14, 82),
			Vector3(226, 17, 170), Vector3(360, 16, 435), Vector3(-140, 17, -340)]:
		for index in 4:
			var center := at + Vector3(rng.randf_range(-9, 9), rng.randf_range(-2, 3), rng.randf_range(-9, 9))
			if not _open_water(center, 10.1) or not _prop_clear(center, 10.05, PackedVector3Array(), 0.0, 0.0, true):
				continue
			gulls.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU), center))
			_record_scenery("gull", center, .85)
	gull_count = gulls.size()
	_batch_props("BayYacht", _colored_mesh(boat, .52), boats, 390.0, null, false, 1.5)
	_batch_props("ShoreGull", _colored_mesh(gull, .78), gulls, 230.0, null, false, 14.0)

func _open_water(at: Vector3, radius: float) -> bool:
	for direction: Vector3 in [Vector3.ZERO, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		var point := at + direction * radius
		if not outside_world(point) or height_at(point.x, point.z) > .36:
			return false
	return true

func _color_triangle(surface: SurfaceTool, first: Vector3, second: Vector3, third: Vector3, tint: Color) -> void:
	surface.set_color(tint)
	for point: Vector3 in [first, second, third]:
		surface.add_vertex(point)

func _colored_mesh(surface: SurfaceTool, roughness: float) -> ArrayMesh:
	var finish := _finish("#ffffff", roughness)
	finish.vertex_color_use_as_albedo = true
	finish.vertex_color_is_srgb = true
	finish.cull_mode = BaseMaterial3D.CULL_DISABLED
	surface.set_material(finish)
	surface.generate_normals()
	return surface.commit()

func _configure_horizon_camera() -> void:
	var active_camera := get_viewport().get_camera_3d()
	if active_camera != null and active_camera.far >= 1000.0 and active_camera.far < HORIZON_FAR:
		active_camera.far = HORIZON_FAR

func _process(delta: float) -> void:
	_configure_horizon_camera()
	# 天气时钟保留原有密度值，渲染层将其换算成深度雾的遮蔽比例。
	var fog_strength := _horizon_fog_density + minf(_environment.fog_density * 95.0, .22)
	var fog_inputs := [_environment.fog_enabled, _environment.fog_light_color, _environment.fog_light_energy,
		_environment.fog_sun_scatter, fog_strength, _environment.fog_height, _environment.fog_height_density,
		_environment.fog_aerial_perspective, _environment.fog_sky_affect]
	if fog_inputs != _fog_inputs:
		_fog_inputs = fog_inputs
		RenderingServer.environment_set_fog(_environment.get_rid(), _environment.fog_enabled,
			_environment.fog_light_color, _environment.fog_light_energy, _environment.fog_sun_scatter, fog_strength,
			_environment.fog_height, _environment.fog_height_density, _environment.fog_aerial_perspective,
			_environment.fog_sky_affect, RenderingServer.ENV_FOG_MODE_DEPTH)
	if _floating_batches.is_empty():
		return
	_scenery_time += delta
	_animation_debt += delta
	if _animation_debt < 1.0 / 24.0:
		return
	_animation_debt = 0.0
	for group: Dictionary in _floating_batches:
		var batch: MultiMeshInstance3D = group.batch
		if batch.position.slide(Vector3.UP).distance_squared_to(_last_rider.slide(Vector3.UP)) > 475.0 ** 2:
			continue
		var rest: Array[Transform3D] = group.rest
		for index in rest.size():
			var pose := rest[index]
			var phase := _scenery_time * .69 + (batch.position.x + pose.origin.x) * .082
			if group.gulls:
				pose.origin += Vector3(cos(phase) * 9.2, sin(phase * 1.3) * 1.4, sin(phase) * 9.2)
				pose.basis = Basis.looking_at(Vector3(-sin(phase), .11 * cos(phase * 1.3), cos(phase))) \
					.rotated(Vector3.FORWARD, sin(phase * 5.8) * .12)
			else:
				pose.origin.y += sin(phase * 1.64) * .14
				pose.basis = pose.basis.rotated(Vector3.RIGHT, sin(phase) * .040) \
					.rotated(Vector3.FORWARD, cos(phase * 1.12) * .060)
			batch.multimesh.set_instance_transform(index, pose)

func _box_batch(label: String, size: Vector3, offset: Vector3, material: Material, poses: Array[Transform3D]) -> void:
	var box := BoxMesh.new()
	box.size = size
	box.material = material
	var parts: Array[Transform3D] = []
	for pose: Transform3D in poses:
		parts.append(pose.translated_local(offset))
	_batch_props(label, box, parts, 155.0)

func _batch_scene(label: String, scene: PackedScene, poses: Array[Transform3D], distance: float, shadows := false) -> void:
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
		_batch_props(label, part.mesh, parts, distance, part.material_override, shadows)
	source.free()

func _batch_props(label: String, mesh: Mesh, poses: Array[Transform3D], distance: float, material: Material = null,
		shadows := false, animated_extent := 0.0) -> void:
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
		var rest: Array[Transform3D] = []
		var animation_bounds := AABB()
		for index in multimesh.instance_count:
			var pose: Transform3D = cells[cell][index]
			pose.origin -= origin
			multimesh.set_instance_transform(index, pose)
			if animated_extent > 0.0:
				rest.append(pose)
				var footprint := pose * mesh.get_aabb()
				animation_bounds = footprint if index == 0 else animation_bounds.merge(footprint)
		var batch := MultiMeshInstance3D.new()
		batch.name = label
		batch.multimesh = multimesh
		batch.material_override = material
		batch.visibility_range_end = distance
		batch.visibility_range_end_margin = 22.0
		batch.lod_bias = .6
		batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		batch.position = origin
		if animated_extent > 0.0:
			batch.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(batch, true)
		if animated_extent > 0.0:
			multimesh.custom_aabb = animation_bounds.grow(animated_extent)
			_floating_batches.append({"batch": batch, "rest": rest, "gulls": label == "ShoreGull"})

func _update_lamps(at: Vector3) -> void:
	if _lamps.is_empty():
		return
	_lamp_anchor = at
	var nearby: Array[Vector3] = []
	for site: Vector3 in _lamp_sites:
		if site.distance_squared_to(at) <= LAMP_RANGE ** 2:
			nearby.append(site)
	nearby.sort_custom(func(first: Vector3, second: Vector3) -> bool:
		return first.distance_squared_to(at) < second.distance_squared_to(at))
	for index in _lamps.size():
		var lamp := _lamps[index]
		lamp.visible = _night > .02 and index < nearby.size()
		if lamp.visible:
			lamp.transform = Transform3D(_lamp_aim[nearby[index]], nearby[index])
			lamp.reset_physics_interpolation()

func set_night_level(level: float) -> void:
	if is_equal_approx(level, _night):
		return
	_night = level
	_sea.set_shader_parameter("night_reflection", level)
	_horizon_fog_density = lerpf(.76, .83, level)
	_horizon_lights.visible = level > .45
	for material: ShaderMaterial in weather_surface_materials():
		material.set_shader_parameter("night_level", level)
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR if level > .02 \
		else Environment.AMBIENT_SOURCE_SKY
	_environment.ambient_light_sky_contribution = 1.0 - level * .87
	_environment.ambient_light_color = Color("#b5c9d5").lerp(Color("#658dcc"), level)
	for window: ShaderMaterial in _windows:
		window.set_shader_parameter("night_level", level)
	_paver.roughness = lerpf(.74, .42, level)
	_update_shop_lights()
	if _lamp_glass != null:
		_lamp_glass.emission_energy_multiplier = 2.1 * level
	for lamp: SpotLight3D in _lamps:
		lamp.light_energy = LAMP_ENERGY * level
	if (_night > .02 and not _lamps.is_empty() and not _lamps[0].visible) or _night <= .02:
		_update_lamps(_last_rider)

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
	var sunlight := smoothstep(.04, .19, direction.y) * (1.0 - _night)
	_sea.set_shader_parameter("glitter_sun", Vector4(direction.x, direction.y, direction.z, sunlight * .33))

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
