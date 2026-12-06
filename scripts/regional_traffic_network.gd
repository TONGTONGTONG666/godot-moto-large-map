extends RefCounted
## Converts the world road network into directed lanes, sidewalks, and intersection paths.

const CELL_SIZE := 128.0
const CROSSWALK_DEPTH := 2.4
const ROAD_SAMPLE_SPACING := 9.0
const LEGACY_MIN_ROAD := 8.0
const GIS_MIN_ROAD := 6.0

class Path:
	var points := PackedVector3Array()
	var meters := PackedFloat32Array()
	var length := 0.0

	func _init(vertices: PackedVector3Array) -> void:
		points = vertices
		meters.append(0.0)
		for i in range(1, points.size()):
			length += points[i].distance_to(points[i - 1])
			meters.append(length)

	func span(at: float) -> int:
		var lo := 0
		var hi := meters.size() - 1
		while hi - lo > 1:
			var mid := (lo + hi) / 2
			if meters[mid] > at:
				hi = mid
			else:
				lo = mid
		return lo

	func fraction(at: float, i: int) -> float:
		return clampf((at - meters[i]) / maxf(meters[i + 1] - meters[i], .001), 0.0, 1.0)

	func sample(at: float) -> Vector3:
		var i := span(at)
		return points[i].lerp(points[i + 1], fraction(at, i))

	func direction(at: float, spread := .8) -> Vector3:
		return (sample(at + spread) - sample(at - spread)).normalized()

	func map_distance(source: Path, at: float) -> float:
		var i := source.span(at)
		return lerpf(meters[i], meters[i + 1], source.fraction(at, i))

class Road:
	var id: String
	var center: Path
	var miter := PackedVector3Array()
	var lanes_forward := 1
	var lanes_reverse := 1
	var lane_width := 3.25
	var paved_half_width := 3.25
	var median_width := 0.0
	var median_taper := 30.0
	var surface := .055
	var sidewalk_height := .085
	var sidewalk_width := 0.0
	var speed := 11.1
	var walks := Vector2i(-1, -1)
	var first: Arm
	var last: Arm
	var centered_one_way := false
	var short_gis := false
	var label: String

	func median_at(station: float) -> float:
		var edge := minf(station, center.length - station)
		return median_width * smoothstep(0.0, median_taper, edge) * .5

	func edge_at(station: float, side: float) -> float:
		if centered_one_way:
			return paved_half_width
		var count := lanes_forward if side > 0.0 else lanes_reverse
		return count * lane_width + median_at(station)

	func offset(at: float, across: float, elevation: float) -> Vector3:
		var i := center.span(at)
		var t := center.fraction(at, i)
		return center.points[i].lerp(center.points[i + 1], t) \
			+ miter[i].lerp(miter[i + 1], t) * across + Vector3.UP * elevation

class Arm:
	var road: int
	var source_node: String
	var stop := false
	var at_start: bool
	var node: int
	var outward: Vector3
	var gate: float
	var zebra: float
	var axis := 0
	var crossing := -1
	var inbound: Array[int] = []
	var outbound: Array[int] = []

	func station(length: float, from_node: float) -> float:
		return from_node if at_start else length - from_node

class Junction:
	var id: String
	var at: Vector3
	var signaled := false
	var crossings := false
	var arms: Array[Arm] = []
	var phase_offset := 0.0
	var walk_clearance := 0.0

class Lane:
	var path: Path
	var first: Arm
	var last: Arm
	var number: int
	var speed: float
	var urban: bool
	var start: float
	var gate: float
	var turns: Array[int] = []
	var neighbors: Array[int] = []
	var forward: bool
	var in_cycle := false
	var can_reach_cycle := false

class Turn:
	var path: Path
	var from_lane: int
	var to_lane: int
	var node: int
	var speed: float
	var side: int
	var weight: float

class Sidewalk:
	var path: Path
	var first: float
	var last: float
	var crossings := Vector2i(-1, -1)
	var road: int

class Crossing:
	var path: Path
	var node: int
	var walks: Vector2i
	var from_start: bool

class Spawn:
	var track: int
	var s: float
	var at: Vector3

class RoadSpan:
	var road: int
	var index: int

class RoadSign:
	var at: Vector3
	var facing: Vector3
	var mph: int

class Cell:
	var cars: Array[Spawn] = []
	var people: Array[Spawn] = []
	var signals: Array[int] = []
	var roads: Array[RoadSpan] = []
	var signs: Array[int] = []

var roads: Array[Road] = []
var nodes: Array[Junction] = []
var lanes: Array[Lane] = []
var turns: Array[Turn] = []
var walks: Array[Sidewalk] = []
var crossings: Array[Crossing] = []
var signs: Array[RoadSign] = []
var cells: Dictionary[Vector2i, Cell] = {}
var _node_ids: Dictionary[String, int] = {}
var _seam_groups: Dictionary[String, String] = {}
var _seam_links: Dictionary[Vector2i, bool] = {}
var _seam_ids: Dictionary[String, int] = {}
var mapped_stops := 0
var _incoming_turns: Array[Array] = []
var _return_routes: Dictionary[int, Dictionary] = {}

func _init(network: Dictionary) -> void:
	for entry: Dictionary in network.get("segments", []):
		if entry.get("seam", false):
			_join_seam(entry)
	for entry: Dictionary in network.get("junctions", []):
		var index := _node(str(entry.get("id", "")), entry.get("at", Vector3.ZERO))
		nodes[index].signaled = nodes[index].signaled or bool(entry.get("signal", false))
		nodes[index].crossings = nodes[index].crossings or bool(entry.get("crossings", false))
	for entry: Dictionary in network.get("segments", []):
		if not entry.get("seam", false):
			_add_road(entry)
	for index in range(nodes.size()):
		_layout_junction(index)
	for at: Vector3 in network.get("stops", []):
		_assign_stop(at)
	for index in range(roads.size()):
		_add_tracks(index)
		_index_road(index)
		_place_signs(roads[index])
	for index in range(nodes.size()):
		_connect_junction(index)
	if bool(network.get("gis", false)):
		_build_cycle_network()

func _build_cycle_network() -> void:
	var marks := PackedInt32Array()
	marks.resize(lanes.size())
	marks.fill(-1)
	var low := marks.duplicate()
	var active := PackedByteArray()
	active.resize(lanes.size())
	var stack: Array[int] = []
	var components: Array[Array] = []
	_incoming_turns.resize(lanes.size())
	for index in lanes.size():
		_incoming_turns[index] = []
	for lane: Lane in lanes:
		for edge: int in lane.turns:
			_incoming_turns[turns[edge].to_lane].append(edge)
	var serial := 0
	for index in lanes.size():
		if marks[index] == -1:
			serial = _tarjan(index, serial, marks, low, active, stack, components)
	var main: Array = []
	for component: Array in components:
		if component.size() > maxi(1, main.size()):
			main = component
	var reachable: Array = main.duplicate()
	for index: int in main:
		lanes[index].in_cycle = true
		lanes[index].can_reach_cycle = true
	var cursor := 0
	while cursor < reachable.size():
		var index: int = reachable[cursor]
		cursor += 1
		for edge: int in _incoming_turns[index]:
			var origin := turns[edge].from_lane
			if not lanes[origin].can_reach_cycle:
				lanes[origin].can_reach_cycle = true
				reachable.append(origin)

func _tarjan(index: int, serial: int, marks: PackedInt32Array, low: PackedInt32Array,
		active: PackedByteArray, stack: Array[int], components: Array[Array]) -> int:
	marks[index] = serial
	low[index] = serial
	serial += 1
	stack.append(index)
	active[index] = 1
	for edge: int in lanes[index].turns:
		var target := turns[edge].to_lane
		if marks[target] == -1:
			serial = _tarjan(target, serial, marks, low, active, stack, components)
			low[index] = mini(low[index], low[target])
		elif active[target]:
			low[index] = mini(low[index], marks[target])
	if low[index] == marks[index]:
		var component: Array[int] = []
		while not stack.is_empty():
			var member: int = stack.pop_back()
			active[member] = 0
			component.append(member)
			if member == index:
				break
		components.append(component)
	return serial

func return_route(home: int) -> Dictionary:
	if _return_routes.has(home):
		return _return_routes[home]
	# 反向搜索给每辆常驻车一条绑定起点车道的回程，避免随机游走错过主街。
	var next: Dictionary[int, int] = {}
	var queue: Array[int] = [home]
	var cursor := 0
	while cursor < queue.size():
		var index := queue[cursor]
		cursor += 1
		for edge: int in _incoming_turns[index]:
			var origin := turns[edge].from_lane
			if origin != home and lanes[origin].in_cycle and not next.has(origin):
				next[origin] = edge
				queue.append(origin)
	_return_routes[home] = next
	return next

func _join_seam(entry: Dictionary) -> void:
	# 短缝并入路口。让转弯曲线跨缝，避免在放不下整车的几米路段排队。
	var start := str(entry.from)
	var end := str(entry.to)
	for id: String in [start, end]:
		if not _seam_ids.has(id):
			_seam_ids[id] = _seam_ids.size()
	var first := _seam_groups.get(start, start) as String
	var last := _seam_groups.get(end, end) as String
	for id: String in _seam_groups.keys():
		if _seam_groups[id] == last:
			_seam_groups[id] = first
	_seam_groups[start] = first
	_seam_groups[end] = first
	if int(entry.lanes_forward) > 0:
		_seam_links[Vector2i(_seam_ids[start], _seam_ids[end])] = true
	if int(entry.lanes_reverse) > 0:
		_seam_links[Vector2i(_seam_ids[end], _seam_ids[start])] = true

func _assign_stop(at: Vector3) -> void:
	var best := INF
	var chosen: Arm
	var junction: Junction
	for node: Junction in nodes:
		for arm: Arm in node.arms:
			var road := roads[arm.road]
			if (road.lanes_reverse if arm.at_start else road.lanes_forward) == 0 or node.arms.size() < 2:
				continue
			var end := road.center.sample(arm.station(road.center.length, 0.0))
			var gate := road.center.sample(arm.station(road.center.length, arm.gate))
			var axis := gate - end
			var sample := end + axis * clampf((at - end).dot(axis) / maxf(axis.length_squared(), .01), 0.0, 1.0)
			var distance := at.distance_squared_to(sample)
			if distance < best:
				best = distance
				chosen = arm
				junction = node
	if chosen == null:
		return
	mapped_stops += 1
	if at.distance_squared_to(junction.at) < 2.0 ** 2:
		for arm: Arm in junction.arms:
			arm.stop = true
	else:
		chosen.stop = true

func cell_at(at: Vector3) -> Vector2i:
	return Vector2i(floori(at.x / CELL_SIZE), floori(at.z / CELL_SIZE))

func _cell(at: Vector3) -> Cell:
	var key := cell_at(at)
	if not cells.has(key):
		cells[key] = Cell.new()
	return cells[key]

func _node(id: String, at: Vector3) -> int:
	id = _seam_groups.get(id, id)
	if not _node_ids.has(id):
		var node := Junction.new()
		node.id = id
		node.at = at
		node.phase_offset = float(posmod(id.hash(), 6799)) * .01
		_node_ids[id] = nodes.size()
		nodes.append(node)
	return _node_ids[id]

func _add_road(entry: Dictionary) -> void:
	var input := PackedVector3Array(entry.get("points", []))
	var from_id := str(entry.get("from", ""))
	var to_id := str(entry.get("to", ""))
	if input.size() < 2 or from_id.is_empty() or to_id.is_empty():
		return
	var points := PackedVector3Array()
	for at: Vector3 in input:
		if not at.is_finite():
			return
		if points.is_empty():
			points.append(at)
			continue
		var last := points[-1]
		var length := last.distance_to(at)
		if length < .025:
			continue
		var divisions := ceili(length / ROAD_SAMPLE_SPACING)
		for i in range(1, divisions + 1):
			points.append(last.lerp(at, float(i) / float(divisions)))
	if points.size() < 2 or points[0].distance_to(points[-1]) < .025:
		return

	var road := Road.new()
	road.id = str(entry.get("id", ""))
	road.label = str(entry.get("label", ""))
	road.center = Path.new(points)
	var gis := bool(entry.get("gis", false))
	if road.center.length < (GIS_MIN_ROAD if gis else LEGACY_MIN_ROAD):
		return
	road.short_gis = gis and road.center.length < LEGACY_MIN_ROAD
	var each_way := int(entry.get("lanes_each_way", 1))
	road.lanes_forward = clampi(int(entry.get("lanes_forward", each_way)), 0, 4)
	road.lanes_reverse = clampi(int(entry.get("lanes_reverse", each_way)), 0, 4)
	road.lane_width = maxf(2.4, float(entry.get("lane_width", 3.25)))
	road.median_width = maxf(0.0, float(entry.get("median_width", 0.0)))
	road.median_taper = maxf(1.0, float(entry.get("median_taper_m", 30.0)))
	var inferred_width := 2.0 * maxf(road.lanes_forward, road.lanes_reverse) * road.lane_width + road.median_width
	road.paved_half_width = float(entry.get("width", inferred_width)) * .5
	road.centered_one_way = gis and min(road.lanes_forward, road.lanes_reverse) == 0
	if road.centered_one_way:
		road.lane_width = minf(road.lane_width, road.paved_half_width * 2.0 / maxi(road.lanes_forward, road.lanes_reverse))
	road.surface = float(entry.get("surface_offset", .055))
	road.sidewalk_height = float(entry.get("sidewalk_offset", .085))
	road.speed = maxf(10.0, float(entry.get("speed_kph", 40.0))) / 3.6
	if bool(entry.get("sidewalks", false)):
		road.sidewalk_width = maxf(.8, float(entry.get("sidewalk_width", 1.8)))

	for i in range(points.size()):
		var incoming := planar(points[i] - points[maxi(0, i - 1)]).normalized()
		var outgoing := planar(points[mini(i + 1, points.size() - 1)] - points[i]).normalized()
		if incoming.is_zero_approx():
			incoming = outgoing
		if outgoing.is_zero_approx():
			outgoing = incoming
		var right := (incoming + outgoing).normalized().cross(Vector3.UP)
		road.miter.append(right / maxf(.65, right.dot(outgoing.cross(Vector3.UP))))

	var road_index := roads.size()
	roads.append(road)
	road.first = _make_arm(road_index, from_id, true)
	road.last = _make_arm(road_index, to_id, false)

func _make_arm(road_index: int, id: String, at_start: bool) -> Arm:
	var road := roads[road_index]
	var at := road.center.points[0] if at_start else road.center.points[-1]
	var arm := Arm.new()
	arm.road = road_index
	arm.source_node = id
	arm.at_start = at_start
	arm.node = _node(id, at)
	var ahead := minf(6.0, road.center.length * .20)
	arm.outward = planar(road.center.sample(arm.station(road.center.length, ahead)) - at).normalized()
	nodes[arm.node].arms.append(arm)
	return arm

func _layout_junction(index: int) -> void:
	var node := nodes[index]
	if node.arms.is_empty():
		return
	var axis := node.arms[0].outward
	var apron := 0.0
	if node.arms.size() > 1:
		for arm: Arm in node.arms:
			apron = maxf(apron, roads[arm.road].paved_half_width + .35)
	for arm: Arm in node.arms:
		var road := roads[arm.road]
		# The road mesh starts each sidewalk beyond the shared junction apron.
		arm.zebra = minf(maxf(4.0, apron + CROSSWALK_DEPTH * .5 + .40), road.center.length * .21)
		arm.gate = minf(arm.zebra + CROSSWALK_DEPTH * .5 + .85, road.center.length * .28)
		if node.arms.size() == 1:
			arm.gate = .6
		if road.short_gis:
			# 短路段的停车空间留给整车，勿由两端路口截走。
			arm.gate = .12
		arm.axis = 0 if absf(axis.dot(arm.outward)) > .72 else 1
	if node.signaled or node.crossings:
		_cell(node.at).signals.append(index)

func _add_tracks(index: int) -> void:
	var road := roads[index]
	for forward: bool in [true, false]:
		var count := road.lanes_forward if forward else road.lanes_reverse
		var first := road.first if forward else road.last
		var last := road.last if forward else road.first
		for number in range(count):
			var lane := Lane.new()
			var offset := road.lane_width * (float(number) + .5)
			if road.centered_one_way:
				offset -= road.lane_width * count * .5
			lane.path = _offset_path(road, offset, road.surface, forward, not forward)
			lane.first = first
			lane.last = last
			lane.forward = forward
			lane.number = number
			lane.speed = road.speed
			lane.urban = road.sidewalk_width > 0.0
			lane.start = _lane_station(lane.path, road.center, first.gate, forward)
			lane.gate = _lane_station(lane.path, road.center, road.center.length - last.gate, forward)
			first.outbound.append(lanes.size())
			last.inbound.append(lanes.size())
			if number > 0:
				lane.neighbors.append(lanes.size() - 1)
				lanes[-1].neighbors.append(lanes.size())
			if not road.short_gis:
				var margin := minf(19.0, (lane.gate - lane.start) * .28)
				_add_spawns(lane.path, lanes.size(), lane.start + margin, lane.gate - margin, 21.0 if lane.urban else 35.0, true)
			lanes.append(lane)

	if road.sidewalk_width <= 0.0:
		return
	for side: int in [-1, 1]:
		var walk := Sidewalk.new()
		walk.road = index
		var edge := road.edge_at(0.0, side) + road.sidewalk_width * .5
		walk.path = _offset_path(road, edge, road.sidewalk_height, side > 0, false)
		walk.first = walk.path.map_distance(road.center, road.first.zebra)
		walk.last = walk.path.map_distance(road.center, road.center.length - road.last.zebra)
		if side < 0:
			road.walks.x = walks.size()
		else:
			road.walks.y = walks.size()
		_add_spawns(walk.path, walks.size(), walk.first + 2.5, walk.last - 2.5, 14.0, false)
		walks.append(walk)

func _offset_path(road: Road, base: float, height: float, right: bool, reverse: bool) -> Path:
	var points := PackedVector3Array()
	for i in range(road.center.points.size()):
		var index := road.center.points.size() - 1 - i if reverse else i
		var station := road.center.meters[index]
		var offset := (base + road.median_at(station)) * (1.0 if right else -1.0)
		points.append(road.center.points[index] + road.miter[index] * offset + Vector3.UP * height)
	return Path.new(points)

func _lane_station(path: Path, center: Path, travel: float, forward: bool) -> float:
	if forward:
		return path.map_distance(center, travel)
	var station := center.length - travel
	var i := center.span(station)
	var mirrored := center.points.size() - 1 - i
	return lerpf(path.meters[mirrored], path.meters[mirrored - 1], center.fraction(station, i))

func parallel_station(from: int, to: int, at: float) -> float:
	return lanes[to].path.map_distance(lanes[from].path, at)

func _add_spawns(path: Path, track: int, first: float, last: float, spacing: float, vehicle: bool) -> void:
	if first > last:
		return
	var count := maxi(1, ceili((last - first) / spacing))
	for i in range(count):
		var spawn := Spawn.new()
		spawn.track = track
		spawn.s = lerpf(first, last, (float(i) + .5) / float(count))
		spawn.at = path.sample(spawn.s)
		var cell := _cell(spawn.at)
		if vehicle:
			cell.cars.append(spawn)
		else:
			cell.people.append(spawn)

func _connect_junction(index: int) -> void:
	var junction := nodes[index]
	for arm: Arm in junction.arms:
		if junction.crossings:
			_add_crossing(arm)
		for lane_index: int in arm.inbound:
			var entry := lanes[lane_index]
			var fallback: Array[int] = []
			for exit_arm: Arm in junction.arms:
				if arm == exit_arm or exit_arm.outbound.is_empty():
					continue
				if arm.source_node != exit_arm.source_node and not _seam_links.has(Vector2i(
						_seam_ids.get(arm.source_node, -1), _seam_ids.get(exit_arm.source_node, -1))):
					continue
				var forward := -arm.outward
				var dot := forward.dot(exit_arm.outward)
				var side := 0 if dot > .72 else (1 if forward.cross(Vector3.UP).dot(exit_arm.outward) > 0.0 else -1)
				var lane_number := mini(entry.number, exit_arm.outbound.size() - 1)
				if side != 0:
					lane_number = 0 if side < 0 else exit_arm.outbound.size() - 1
				var turn_index := _add_turn(lane_index, exit_arm.outbound[lane_number], side, dot)
				if side == 0 or (side < 0 and entry.number == 0) or (side > 0 and entry.number == arm.inbound.size() - 1):
					entry.turns.append(turn_index)
				else:
					fallback.append(turn_index)
			if entry.turns.is_empty():
				entry.turns.assign(fallback)

func _add_turn(from: int, to: int, side: int, alignment: float) -> int:
	var entry := lanes[from]
	var exit := lanes[to]
	var a := entry.path.sample(entry.gate)
	var d := exit.path.sample(exit.start)
	var reach := clampf(a.distance_to(d) * .43, 1.2, 11.5)
	var b := a + entry.path.direction(entry.gate) * reach
	var c := d - exit.path.direction(exit.start) * reach
	var points := PackedVector3Array()
	var divisions := clampi(ceili(a.distance_to(d) / 1.35), 8, 32)
	for step in range(divisions + 1):
		var t := float(step) / float(divisions)
		var middle := b.lerp(c, t)
		points.append(a.lerp(b, t).lerp(middle, t).lerp(middle.lerp(c.lerp(d, t), t), t))
	var turn := Turn.new()
	turn.path = Path.new(points)
	turn.from_lane = from
	turn.to_lane = to
	turn.node = entry.last.node
	turn.side = side
	turn.speed = minf(entry.speed, exit.speed)
	if side != 0:
		turn.speed = minf(turn.speed, lerpf(5.2, 9.3, clampf((alignment + .65) / 1.4, 0.0, 1.0)))
	turn.weight = (7.0 if side == 0 else 2.2) * lerpf(.75, 1.25, clampf(exit.speed / entry.speed, 0.0, 1.0))
	turns.append(turn)
	return turns.size() - 1

func _add_crossing(arm: Arm) -> void:
	var road := roads[arm.road]
	if road.walks.x < 0:
		return
	var at := arm.station(road.center.length, arm.zebra)
	var left := walks[road.walks.x]
	var right := walks[road.walks.y]
	var path := Path.new(PackedVector3Array([
		left.path.sample(left.first if arm.at_start else left.last),
		road.offset(at, -road.edge_at(at, -1.0), road.surface),
		road.offset(at, road.edge_at(at, 1.0), road.surface),
		right.path.sample(right.first if arm.at_start else right.last),
	]))
	var crossing := Crossing.new()
	crossing.path = path
	crossing.node = arm.node
	crossing.walks = road.walks
	crossing.from_start = arm.at_start
	arm.crossing = crossings.size()
	if arm.at_start:
		left.crossings.x = arm.crossing
		right.crossings.x = arm.crossing
	else:
		left.crossings.y = arm.crossing
		right.crossings.y = arm.crossing
	crossings.append(crossing)
	var node := nodes[arm.node]
	node.walk_clearance = maxf(node.walk_clearance, path.length / 1.12 + 1.0)

func _index_road(index: int) -> void:
	var road := roads[index]
	var points := road.center.points
	for i in range(points.size() - 1):
		var span := RoadSpan.new()
		span.road = index
		span.index = i
		var edge := road.paved_half_width + 1.5
		var margin := Vector3(edge, 0.0, edge)
		var first := cell_at(points[i].min(points[i + 1]) - margin)
		var last := cell_at(points[i].max(points[i + 1]) + margin)
		for x in range(first.x, last.x + 1):
			for z in range(first.y, last.y + 1):
				_cell(Vector3(x * CELL_SIZE, 0.0, z * CELL_SIZE)).roads.append(span)

func _place_signs(road: Road) -> void:
	for arm: Arm in [road.first, road.last]:
		if arm.outbound.is_empty():
			continue
		var side := 1.0 if arm.at_start else -1.0
		var changed_limit := nodes[arm.node].arms.size() == 1
		for other: Arm in nodes[arm.node].arms:
			if arm != other and absf(roads[other.road].speed - road.speed) > .5:
				changed_limit = true
		var distance := arm.gate + 13.0 if changed_limit else 100.0
		while distance < road.center.length * .52:
			var s := arm.station(road.center.length, distance)
			var sign_data := RoadSign.new()
			var shoulder := maxf(road.paved_half_width, road.edge_at(s, side))
			sign_data.at = road.offset(s, side * (shoulder + road.sidewalk_width + .52), road.surface)
			sign_data.facing = planar(road.center.direction(s)).normalized() * -side
			sign_data.mph = roundi(road.speed * 3.6 * .621371)
			_cell(sign_data.at).signs.append(signs.size())
			signs.append(sign_data)
			distance += 820.0

static func planar(value: Vector3) -> Vector3:
	return Vector3(value.x, 0.0, value.z)
