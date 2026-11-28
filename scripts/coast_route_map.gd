extends RefCounted
## Physical road strips are joined only at the junctions declared by the world.
const RegionalRoads = preload("res://scripts/american_routes.gd")
const CELL_METRES := 48.0
var _graph := AStar3D.new()
var _segments: Array[Dictionary] = []
var _cells: Dictionary = {}
var _road_names: Array[String] = []
var _road_ids: Dictionary = {}

func build(routes: Array[Dictionary]) -> void:
	_graph.clear()
	_segments.clear()
	_cells.clear()
	_road_names.clear()
	_road_ids.clear()
	var junction_samples: Array[Dictionary] = []
	for index: int in routes.size():
		_road_ids[routes[index].id] = index
		junction_samples.append({})
	# Keep the junction samples even where the regular route sampling skips them.
	var connections: Array[Array] = []
	for index: int in routes.size():
		for junction: Dictionary in routes[index].get("joins", []):
			if not _road_ids.has(junction.road):
				continue
			var other: int = _road_ids[junction.road]
			var first := _nearest_sample(routes[index].points, junction.at)
			var second := _nearest_sample(routes[other].points, junction.get("other_at", junction.at))
			junction_samples[index][first] = -1
			junction_samples[other][second] = -1
			connections.append([index, first, other, second, junction.get("directed", false)])
	for index: int in routes.size():
		var route: Dictionary = routes[index]
		_road_names.append(str(route.get("title", _road_title(route.id))))
		if float(route.get("median_width", 0.0)) > 0.0:
			_build_divided_road(index, route, junction_samples[index])
			continue
		var road := PackedInt64Array()
		var points: PackedVector3Array = route.points
		for i: int in points.size():
			if route.get("gis", false) or i % 4 == 0 or i == points.size()-1 or junction_samples[index].has(i):
				var id := _graph.get_available_point_id()
				_graph.add_point(id, points[i])
				if not road.is_empty():
					_segment(road[-1], id, index, route.get("oneway", false))
				road.append(id)
				if junction_samples[index].has(i):
					junction_samples[index][i] = id
		if road.size() > 2 and route.get("closed", false):
			_segment(road[-1], road[0], index)
	for pair: Array in connections:
		var first: int = junction_samples[pair[0]][pair[1]]
		var second: int = junction_samples[pair[2]][pair[3]]
		if pair[4]:
			_graph.connect_points(first, second, false)
		else:
			_connect(first, second)

func _build_divided_road(index: int, route: Dictionary, junction_samples: Dictionary) -> void:
	var points: PackedVector3Array = route.points
	var end := points.size() - 1
	var along := PackedFloat32Array([0.0])
	for i: int in range(1, points.size()):
		var run := points[i] - points[i - 1]
		along.append(along[-1] + Vector2(run.x, run.z).length())
	var entry := _add_point(points[0])
	var exit := _add_point(points[-1])
	junction_samples[0] = entry
	junction_samples[end] = exit
	for direction: int in [1, -1]:
		var previous := entry if direction > 0 else exit
		for step: int in range(1, end):
			var i := step if direction > 0 else end - step
			if step % 2 != 0:
				continue
			var forward := (points[i + direction] - points[i - direction]).slide(Vector3.UP).normalized()
			var taper := smoothstep(0.0, 14.0, minf(along[i], along[-1] - along[i]))
			var lane := RegionalRoads.median_half(route, along[i], along[-1]) + float(route.lane_width) * .5 * taper
			var id := _add_point(points[i] + forward.cross(Vector3.UP) * lane)
			_segment(previous, id, index, true)
			previous = id
		_segment(previous, exit if direction > 0 else entry, index, true)

func _add_point(at: Vector3) -> int:
	var id := _graph.get_available_point_id()
	_graph.add_point(id, at)
	return id

func path(from: Vector3, road_index: int, access: PackedVector3Array) -> PackedVector3Array:
	if access.is_empty():
		return PackedVector3Array()
	var result := path_between(snap(from), snap(access[0], road_index))
	if not result.is_empty():
		for at: Vector3 in access:
			if result[-1].distance_squared_to(at) > .0025:
				result.append(at)
	return result

func road_index(id: String) -> int:
	return _road_ids.get(id, -1)

func road_name(index: int) -> String:
	return _road_names[index] if index >= 0 and index < _road_names.size() else "道路"

func snap(at: Vector3, road_index_hint: int = -1, use_height: bool = true, limit: float = INF) -> Dictionary:
	var best := limit * limit
	var result := {}
	var horizontal := Vector2(at.x, at.z)
	var candidates := _segments if is_inf(limit) else _near_edges(horizontal, limit)
	for edge: Dictionary in candidates:
		if road_index_hint >= 0 and edge.road != road_index_hint:
			continue
		var offset: Vector2 = horizontal-edge.origin
		var ratio := clampf(offset.dot(edge.span)*float(edge.inverse_squared), 0.0, 1.0)
		var flat_distance: float = (offset-Vector2(edge.span)*ratio).length_squared()
		if flat_distance >= best:
			continue
		var projected: Vector3 = edge.from.lerp(edge.to, ratio)
		var height_difference := (at.y-projected.y) * .75 if use_height else 0.0
		var score := flat_distance + height_difference*height_difference
		if score < best:
			best = score
			result = {"point": projected, "first": edge.first, "second": edge.second,
				"road": edge.road, "distance": sqrt(flat_distance), "one_way": edge.one_way, "ratio": ratio}
	return result

func path_between(start: Dictionary, finish: Dictionary) -> PackedVector3Array:
	if start.is_empty() or finish.is_empty():
		return PackedVector3Array()
	if start.first == finish.first and start.second == finish.second:
		if not start.get("one_way", false) or start.ratio <= finish.ratio:
			return PackedVector3Array([start.point, finish.point])
	# Temporary endpoints lie on their road edges so a route never starts with
	# a backwards hop to the nearest sampled vertex.
	var first := _add_point(start.point)
	_graph.connect_points(first, start.second, false)
	if not start.get("one_way", false):
		_graph.connect_points(first, start.first, false)
	var last := _add_point(finish.point)
	_graph.connect_points(finish.first, last, false)
	if not finish.get("one_way", false):
		_graph.connect_points(finish.second, last, false)
	var result := _graph.get_point_path(first, last)
	_graph.remove_point(last)
	_graph.remove_point(first)
	return result

func _segment(first: int, second: int, road: int, one_way: bool = false) -> void:
	_graph.connect_points(first, second, not one_way)
	var from := _graph.get_point_position(first)
	var to := _graph.get_point_position(second)
	var span := Vector2(to.x-from.x, to.z-from.z)
	if span.length_squared() > .0025:
		var origin := Vector2(from.x, from.z)
		var edge := {"first": first, "second": second, "from": from, "to": to, "road": road,
			"origin": origin, "span": span, "inverse_squared": 1.0/span.length_squared(), "one_way": one_way}
		_segments.append(edge)
		var start_cell := Vector2i((origin.min(origin+span)/CELL_METRES).floor())
		var end_cell := Vector2i((origin.max(origin+span)/CELL_METRES).floor())
		for x: int in range(start_cell.x,end_cell.x+1):
			for z: int in range(start_cell.y,end_cell.y+1):
				var cell := Vector2i(x,z)
				if not _cells.has(cell):
					_cells[cell] = []
				_cells[cell].append(edge)

func _near_edges(at: Vector2, radius: float) -> Array[Dictionary]:
	var edges: Array[Dictionary] = []
	var first := Vector2i(((at-Vector2.ONE*radius)/CELL_METRES).floor())
	var last := Vector2i(((at+Vector2.ONE*radius)/CELL_METRES).floor())
	for x: int in range(first.x,last.x+1):
		for z: int in range(first.y,last.y+1):
			for edge: Dictionary in _cells.get(Vector2i(x,z), []):
				edges.append(edge)
	return edges

func _connect(first: int, second: int) -> void:
	if first != second and not _graph.are_points_connected(first, second):
		_graph.connect_points(first, second)

func _nearest_sample(points: PackedVector3Array, at: Vector3) -> int:
	var closest := 0
	var distance := INF
	for index: int in points.size():
		var next_distance := points[index].distance_squared_to(at)
		if next_distance < distance:
			closest = index
			distance = next_distance
	return closest

func _road_title(id: String) -> String:
	match id:
		"island": return "环岛海岸公路"
		"crossing": return "海峡大桥"
		"mainland": return "大陆环线"
		"island_trail": return "西岸林道"
		"town_main": return "海滨大道"
		"town_north": return "北市街"
		"town_backstreet": return "西街坡道"
		"town_park_loop": return "松坡林道"
		"practice_entry", "practice_lane": return "海滨练习场"
	return "海岸支路"
