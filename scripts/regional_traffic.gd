extends Node3D
## Simulates a bounded section of the road network around the active rider.

const Network = preload("res://scripts/regional_traffic_network.gd")
const Art = preload("res://scripts/regional_traffic_art.gd")
const MAX_CARS := 34
const GIS_LOOP_CARS := 24
const MAX_PEOPLE := 16
const MAX_SIGNALS := 12
const MAX_LIMIT_SIGNS := 16
const CAR_RADIUS := 360.0
const TERMINAL_RECYCLE_DISTANCE := 25.0
const PEOPLE_RADIUS := 155.0
const FIXTURE_RADIUS := 318.0
const REFRESH := .33
const MIN_GAP := 2.15
const GREEN_SECONDS := 17.0
const AMBER_SECONDS := 3.0
const ALL_RED_SECONDS := 2.0
const WALK_SECONDS := 4.8
const AXIS_SECONDS := GREEN_SECONDS + AMBER_SECONDS + ALL_RED_SECONDS
enum Lamp { RED, YELLOW, GREEN }

class Car:
	var rig: Art.Vehicle
	var id := 0
	var body: Node3D
	var length := 2.05
	var width := .76
	var lane: int
	var s: float
	var speed: float
	var pace: float
	var turn := -1
	var in_turn := false
	var reserved := false
	var release_at := -1.0
	var waiting := 0.0
	var stopped := 0.0
	var destination_lane := -1
	var lane_change := 0.0
	var route: Dictionary[int, int] = {}
	var rider_limit := INF
	var reaction := 1.12
	var clearance := MIN_GAP
	var passing := false
	var cycle_home := -1
	var cycle_departure := -1

class Walker:
	var rig: Art.Person
	var sidewalk: int
	var s: float
	var direction: float
	var pace: float
	var gait := 0.0
	var stride := 1.0
	var crossing := -1
	var waiting := 0.0
	var decided := false
	var will_cross := false

class RoadPosition:
	var road: Network.Road
	var station: float
	var across: float
	var tangent: Vector3

var graph: Network
var _ground_height: Callable
var _art := Art.new()
var _rng := RandomNumberGenerator.new()
var _cars: Array[Car] = []
var _people: Array[Walker] = []
var _idle_cars: Array[Art.Vehicle] = []
var _idle_people: Array[Art.Person] = []
var _junction_cache: Dictionary[int, Art.SignalFixture] = {}
var _signals: Dictionary[int, Art.SignalFixture] = {}
var _limit_signs: Dictionary[int, Node3D] = {}
var _last_phase: Dictionary[int, Vector3i] = {}
var _reservations: Dictionary[int, Array] = {}
var _occupancy: Dictionary[int, Array] = {}
var _turn_conflicts: Dictionary[Vector2i, bool] = {}
var _phase: Dictionary[int, Vector3i] = {}
var _crossers: Dictionary[int, int] = {}
var _pedestrian_queue: Dictionary[int, bool] = {}
var _clock := 0.0
var _refresh_in := 0.0
var _last_rider := Vector3.INF
var _gis := false
var _loop_traffic := false
var _next_id := 1
var _rivals: Array[Car] = []
var _lane_snapshot: Dictionary = {}
var _exit_claims: Dictionary[int, Car] = {}
var _yield_speed: Dictionary[int, float] = {}
var _sweep := BoxShape3D.new()

func configure(network: Dictionary, world: Node3D = null) -> void:
	_clear_active()
	for fixture: Art.SignalFixture in _junction_cache.values():
		fixture.root.free()
	_junction_cache.clear()
	_ground_height = Callable(world, &"height_at") if world != null else Callable()
	_gis = bool(network.get("gis", false))
	_loop_traffic = _gis and world != null and "is_monterey" in world
	_sweep.size = Vector3(.76, .72, 2.05)
	graph = Network.new(network)
	# 路口标线和灯架随路网固定，在加载时生成，骑行时只切换显示和灯相。
	for cell: Network.Cell in graph.cells.values():
		for index: int in cell.signals:
			var fixture := _art.junction(self, graph, index)
			fixture.root.hide()
			_junction_cache[index] = fixture
	_turn_conflicts.clear()
	_clock = 0.0
	_rng.seed = 80186

func lane_snapshot() -> Dictionary:
	return _lane_snapshot

func register_rival(body: Node3D, lane: int, station: float, route: Dictionary[int, int]) -> Car:
	var car := Car.new()
	car.id = _next_id
	_next_id += 1
	car.body = body
	car.lane = lane
	car.s = station
	car.route = route
	car.turn = route.get(lane, -1)
	car.pace = 1.0
	_rivals.append(car)
	_place_car(car)
	return car

func unregister_rival(car: Car, force := false) -> bool:
	if not force and (car.in_turn or car.release_at >= 0.0 or car.destination_lane >= 0):
		car.passing = false
		return false
	_release(car)
	_rivals.erase(car)
	return true

func _snapshot_row(snapshot: Dictionary, car: Car, lane: int, station: float) -> void:
	if not snapshot.has(lane):
		snapshot[lane] = []
	var row := {"id": car.id, "s": station, "rear": station - car.length * .5,
		"front": station + car.length * .5, "speed": car.speed, "turn": car.turn,
		"entering": not car.in_turn and car.release_at < 0.0,
		"direction": graph.lanes[lane].path.direction(station)}
	row.make_read_only()
	snapshot[lane].append(row)

func _publish_snapshot(actors: Array[Car]) -> void:
	var snapshot := {}
	for car: Car in actors:
		if car.in_turn:
			var turn := graph.turns[car.turn]
			_snapshot_row(snapshot, car, car.lane, graph.lanes[car.lane].gate + car.s)
			_snapshot_row(snapshot, car, turn.to_lane, graph.lanes[turn.to_lane].start - (turn.path.length - car.s))
			continue
		_snapshot_row(snapshot, car, car.lane, car.s)
		if car.destination_lane >= 0:
			_snapshot_row(snapshot, car, car.destination_lane,
				graph.parallel_station(car.lane, car.destination_lane, car.s))
	for rows: Array in snapshot.values():
		rows.sort_custom(func(first: Dictionary, second: Dictionary) -> bool:
			return first.s < second.s or (first.s == second.s and first.id < second.id))
		rows.make_read_only()
	snapshot.make_read_only()
	_lane_snapshot = snapshot

func _plan_formation() -> void:
	_yield_speed.clear()
	for car: Car in _cars:
		if car.in_turn or car.reserved or _queued(car.lane, car.s, car.id):
			continue
		for neighbor: int in graph.lanes[car.lane].neighbors:
			var alongside := graph.parallel_station(car.lane, neighbor, car.s)
			for row: Dictionary in _lane_snapshot.get(neighbor, []):
				var difference: float = alongside - row.s
				if absf(difference) > car.length * .5 + (row.front - row.rear) * .5 + .9 \
						or _queued(neighbor, row.s, row.id):
					continue
				if difference < -.20 or (absf(difference) <= .20 and car.id > row.id):
					var limit := maxf(0.0, row.speed - 2.8)
					_yield_speed[car.id] = minf(_yield_speed.get(car.id, INF), limit)

func _queued(lane_id: int, station: float, id: int) -> bool:
	var lane := graph.lanes[lane_id]
	if lane.gate - station < 22.0 and (lane.last.stop or _lamp(lane.last.node, lane.last.axis) != Lamp.GREEN \
			or _pedestrian_queue.has(lane.last.node) or _crossers.has(lane.last.node)):
		return true
	for row: Dictionary in _lane_snapshot.get(lane_id, []):
		if row.id != id and row.s > station and row.rear - station < 8.0 and row.speed < 2.0:
			return true
	return false

func set_night_level(level: float) -> void:
	_art.set_night_level(level)

## Uses the physical carriageway and the deck height, including bridges above another road.
func speed_limit_at(at: Vector3) -> float:
	var located := _road_position(at, Vector3.ZERO)
	return located.road.speed * 3.6 if located != null else 0.0

## Returns the next stop bar in the rider's direction, within 145 metres on the current segment.
func upcoming_signal(at: Vector3, forward: Vector3) -> Dictionary:
	var heading := Network.planar(forward).normalized()
	if heading.is_zero_approx():
		return {}
	var located := _road_position(at, heading)
	if located == null:
		return {}
	var road := located.road
	var side := 1.0 if heading.dot(located.tangent) > 0.0 else -1.0
	var arm := road.last if side > 0.0 else road.first
	var node := graph.nodes[arm.node]
	if not node.signaled or arm.inbound.is_empty() or located.across * side < -.75:
		return {}
	var stop := arm.station(road.center.length, arm.gate)
	var distance := (stop - located.station) * side
	if distance < -.10 or distance > 145.0:
		return {}
	var state: String = ["red", "yellow", "green"][_lamp(arm.node, arm.axis)]
	var across := clampf(located.across * side, road.median_at(stop) + .2, road.edge_at(stop, side) - .2)
	return {
		"junction_id": node.id,
		"segment_id": road.id,
		"state": state,
		"distance_m": maxf(0.0, distance),
		"stop_position": road.offset(stop, across * side, road.surface),
	}

## Tests a single movement sample against the marked inbound face of each nearby red signal.
func crossed_red_signal(previous: Vector3, at: Vector3) -> bool:
	if graph == null:
		return false
	var motion := Network.planar(at - previous)
	if motion.length_squared() < .00001 or motion.length_squared() > 48.0 ** 2:
		return false
	var cell := graph.cell_at(previous.lerp(at, .5))
	for x in range(cell.x - 1, cell.x + 2):
		for z in range(cell.y - 1, cell.y + 2):
			var bucket: Network.Cell = graph.cells.get(Vector2i(x, z))
			if bucket == null:
				continue
			for index: int in bucket.signals:
				var node := graph.nodes[index]
				if not node.signaled or not _near(node.at, previous, 70.0, 12.0):
					continue
				for arm: Network.Arm in node.arms:
					if not arm.inbound.is_empty() and _lamp(index, arm.axis) == Lamp.RED and _crossed_bar(arm, previous, at, motion):
						return true
	return false

func _road_position(at: Vector3, heading: Vector3) -> RoadPosition:
	if graph == null:
		return null
	var cell: Network.Cell = graph.cells.get(graph.cell_at(at))
	if cell == null:
		return null
	var best := INF
	var result: RoadPosition
	for section: Network.RoadSpan in cell.roads:
		var road := graph.roads[section.road]
		var a := road.center.points[section.index]
		var b := road.center.points[section.index + 1]
		var span := Network.planar(b - a)
		var fraction := clampf((at - a).dot(span) / maxf(.0001, span.length_squared()), 0.0, 1.0)
		var offset := at - a.lerp(b, fraction)
		if absf(offset.y - road.surface) > 2.6:
			continue
		var tangent := span.normalized()
		var alignment := 1.0 if heading.is_zero_approx() else absf(heading.dot(tangent))
		if alignment < .40:
			continue
		var station := lerpf(road.center.meters[section.index], road.center.meters[section.index + 1], fraction)
		var across := offset.dot(tangent.cross(Vector3.UP))
		var edge := maxf(road.paved_half_width, road.edge_at(station, 1.0 if across >= 0.0 else -1.0))
		if Network.planar(offset).length_squared() > (edge + .42) ** 2:
			continue
		var score := offset.length_squared() + offset.y ** 2 * 3.0 + (1.0 - alignment) * 23.0
		if score < best:
			best = score
			if result == null:
				result = RoadPosition.new()
			result.road = road
			result.station = station
			result.across = across
			result.tangent = tangent
	return result

func _crossed_bar(arm: Network.Arm, previous: Vector3, at: Vector3, motion: Vector3) -> bool:
	var road := graph.roads[arm.road]
	var station := arm.station(road.center.length, arm.gate)
	var origin := road.offset(station, 0.0, road.surface)
	var tangent := Network.planar(road.center.direction(station)).normalized()
	var side := -1.0 if arm.at_start else 1.0
	var outward := tangent * -side
	var before := (previous - origin).dot(outward)
	var after := (at - origin).dot(outward)
	if before <= 0.0 or after > 0.0 or motion.normalized().dot(outward) > -.35:
		return false
	var offset := previous.lerp(at, before / (before - after)) - origin
	var lateral := offset.dot(tangent.cross(Vector3.UP)) * side
	return absf(offset.y) < 2.55 and lateral >= road.median_at(station) - .16 and lateral <= road.edge_at(station, side) + .14

func step(delta: float, rider: Vector3, allowed: bool) -> void:
	if graph == null or graph.lanes.is_empty():
		return
	if not allowed:
		if not _cars.is_empty() or not _people.is_empty() or not _signals.is_empty() or not _limit_signs.is_empty():
			_clear_active()
		return
	_clock += delta
	_refresh_in -= delta
	if _refresh_in <= 0.0 or _last_rider.distance_squared_to(rider) > 68.0 ** 2:
		_refresh_in = REFRESH
		var first_scan := _last_rider.distance_squared_to(rider) > 68.0 ** 2
		_last_rider = rider
		_stream(rider, first_scan)
	_occupancy.clear()
	_phase.clear()
	_crossers.clear()
	_pedestrian_queue.clear()
	for car: Car in _cars:
		if not car.in_turn:
			if not _occupancy.has(car.lane):
				_occupancy[car.lane] = []
			_occupancy[car.lane].append(car)
	var actors: Array[Car] = _cars
	if _gis:
		# 每帧先冻结车辆状态，再按等待时长仲裁，最后统一提交车身位置。
		actors = _cars.duplicate()
		actors.append_array(_rivals)
		_publish_snapshot(actors)
	for person: Walker in _people:
		_step_person(person, rider, delta)
	# Older queues get the first opportunity to reserve a clear intersection.
	if not _gis:
		_cars.sort_custom(func(a: Car, b: Car) -> bool: return a.waiting > b.waiting)
	var camera := get_viewport().get_camera_3d()
	for i in range(_cars.size() - 1, -1, -1):
		var car := _cars[i]
		var lane := graph.lanes[car.lane]
		if car.in_turn or not lane.turns.is_empty() or car.s < _terminal_stop(lane, car) - .06:
			continue
		var at := car.rig.body.global_position
		var distance := Network.planar(at - rider).length_squared()
		if distance >= TERMINAL_RECYCLE_DISTANCE ** 2 and not Art.in_near_view(camera, at, distance):
			if _gis:
				actors.erase(car)
			_retire_car(i)
	if _gis:
		actors.sort_custom(func(first: Car, second: Car) -> bool:
			return first.waiting > second.waiting or (first.waiting == second.waiting and first.id < second.id))
		_plan_formation()
		var changes: Array[Car] = []
		for car: Car in actors:
			if car.destination_lane >= 0:
				changes.append(car)
		for car: Car in _rivals:
			_plan_pass(car, changes)
		var distances := PackedFloat32Array()
		for car: Car in actors:
			distances.append(_step_car(car, rider, delta))
		for index in actors.size():
			_place_car(actors[index], distances[index])
	else:
		for car: Car in _cars:
			_step_car(car, rider, delta)
	for index: int in _signals:
		var phase := _live_phase(index)
		var displayed := Vector3i(phase.x, phase.y, int(phase.z == 1 and not _reservations.has(index)))
		if _last_phase.get(index, Vector3i(-1, -1, -1)) != displayed:
			_signals[index].show_phase(displayed.x, displayed.y, displayed.z == 1)
			_last_phase[index] = displayed

func _step_car(car: Car, rider: Vector3, delta: float) -> float:
	var lane := graph.lanes[car.lane]
	var path := graph.turns[car.turn].path if car.in_turn else lane.path
	var position := path.sample(car.s)
	var forward := Network.planar(path.direction(car.s)).normalized()
	var half := car.length * .5
	var maximum := minf(lane.speed * car.pace, car.rider_limit)
	var advance_cap := INF
	var old_speed := car.speed

	if car.in_turn:
		var connection := graph.turns[car.turn]
		maximum = minf(maximum, connection.speed)
		if not _exit_has_room(connection, car, car.clearance):
			advance_cap = maxf(0.0, path.length - car.s)
			maximum = minf(maximum, _brake_for(advance_cap))
	else:
		if _gis:
			var limit := _follow_snapshot(car, car.lane, car.s)
			if car.destination_lane >= 0:
				var other := _follow_snapshot(car, car.destination_lane,
					graph.parallel_station(car.lane, car.destination_lane, car.s))
				limit = Vector2(minf(limit.x, other.x), minf(limit.y, other.y))
			maximum = minf(maximum, minf(limit.x, _yield_speed.get(car.id, INF)))
			advance_cap = minf(advance_cap, limit.y)
		else:
			for other: Car in _occupancy.get(car.lane, []):
				if other == car or other.in_turn or other.lane != car.lane or other.s <= car.s:
					continue
				var clear := maxf(0.0, other.s - car.s - half - other.length * .5 - MIN_GAP)
				var desired := other.speed + (clear - car.speed * 1.12) * .62
				if other.speed <= .25:
					desired = _brake_for(clear)
				maximum = minf(maximum, maxf(0.0, desired))
				advance_cap = minf(advance_cap, clear)
		if car.release_at >= 0.0 and car.s >= car.release_at:
			_release(car)
			car.turn = _next_turn(car)
		if car.release_at >= 0.0 and graph.roads[lane.first.road].short_gis:
			# 车尾刚清出上一个路口即交接预约，下一帧先处理本站停车线。
			advance_cap = minf(advance_cap, car.release_at - car.s)
		if car.turn >= 0 and car.release_at < 0.0:
			var line := lane.gate - half - .36
			var stop_distance := maxf(0.0, line - car.s)
			var connection := graph.turns[car.turn]
			var lamp := _lamp(connection.node, lane.last.axis)
			var can_stop := stop_distance > car.speed ** 2 / (2.0 * 4.7)
			if lane.last.stop and not graph.nodes[connection.node].signaled and car.stopped < .85:
				car.stopped = car.stopped + delta if car.speed < .18 and stop_distance < .46 else 0.0
			if car.reserved and car.s < line and (lamp == Lamp.RED or (lamp == Lamp.YELLOW and can_stop)):
				_release(car)
			if not car.reserved:
				var entry_window := maxf(2.8, car.speed * .26)
				if lamp == Lamp.YELLOW:
					entry_window = maxf(entry_window, car.speed * car.speed / (2.0 * 4.7))
				if stop_distance <= entry_window and advance_cap > .9 and car.destination_lane < 0 \
						and _may_reserve(car, connection, lamp, stop_distance):
					car.reserved = true
					if not _reservations.has(connection.node):
						_reservations[connection.node] = []
					_reservations[connection.node].append(car)
					if _gis:
						_exit_claims[connection.to_lane] = car
				if not car.reserved:
					maximum = minf(maximum, _brake_for(stop_distance))
					advance_cap = minf(advance_cap, stop_distance)
					if car.speed < .75 and stop_distance < 1.3:
						car.waiting += delta
			var bend_distance := maxf(0.0, lane.gate - car.s)
			maximum = minf(maximum, sqrt(connection.speed ** 2 + 2.0 * 3.1 * bend_distance))
		elif lane.turns.is_empty():
			var remaining := maxf(0.0, _terminal_stop(lane, car) - car.s)
			maximum = minf(maximum, _brake_for(remaining))
			advance_cap = minf(advance_cap, remaining)
		# Look through the point samples to reduce speed before tight road curves.
		var look := maxf(5.0, car.speed * .90)
		var alignment := forward.dot(Network.planar(path.direction(car.s + look)).normalized())
		if alignment < .98:
			maximum = minf(maximum, sqrt(2.4 * look / maxf(.10, acos(clampf(alignment, -1.0, 1.0)))))

	var rider_delta := rider - position
	if absf(rider_delta.y) < 2.5:
		var ahead := rider_delta.dot(forward)
		var sideways := absf(rider_delta.dot(forward.cross(Vector3.UP)))
		if sideways < car.width * .5 + .60 and ahead > -.30 and ahead < 69.0:
			var clearance := maxf(0.0, ahead - half - 2.05)
			maximum = minf(maximum, _brake_for(clearance))
			advance_cap = minf(advance_cap, clearance)
	car.speed = move_toward(car.speed, maximum, delta * (6.2 if maximum < car.speed else 2.15))
	var travel := minf(car.speed * delta, advance_cap)
	var next_blend := car.lane_change
	if car.destination_lane >= 0:
		next_blend = minf(1.0, car.lane_change + delta / 1.25)
	# 原道跟车限制纵向距离。即使已经停稳，也可在本帧扫掠通过时单独横移。
	if car.rig == null and _rival_clearance(car, travel, next_blend) < .999:
		travel = 0.0
		next_blend = car.lane_change
	if travel < car.speed * delta:
		car.speed = travel / maxf(delta, .001)
	car.s += travel
	if car.destination_lane >= 0:
		car.lane_change = next_blend
		if car.lane_change >= 1.0:
			car.s = graph.parallel_station(car.lane, car.destination_lane, car.s)
			car.lane = car.destination_lane
			car.destination_lane = -1
			car.lane_change = 0.0
			car.turn = _next_turn(car)

	if car.in_turn and car.s >= path.length:
		var exit := graph.turns[car.turn].to_lane
		var exit_lane := graph.lanes[exit]
		car.s = exit_lane.start + (car.s - path.length)
		car.lane = exit
		car.in_turn = false
		car.release_at = exit_lane.start + half + (.05 if graph.roads[exit_lane.first.road].short_gis else 1.0)
	elif not car.in_turn and car.reserved and car.release_at < 0.0 and car.s >= lane.gate:
		car.s -= lane.gate
		car.in_turn = true
		car.waiting = 0.0
		car.stopped = 0.0
	if not _gis:
		_place_car(car, travel)
	if car.rig == null:
		return travel
	var requested_speed := minf(maximum, advance_cap / maxf(delta, .001))
	car.rig.update_brakes(old_speed, requested_speed, car.speed, delta)
	var blink := fposmod(_clock, .84) < .43
	var side := graph.turns[car.turn].side if car.turn >= 0 else 0
	var signalling := blink and (car.in_turn or (car.release_at < 0.0 and lane.gate - car.s < maxf(16.0, car.speed * 1.4)))
	car.rig.left.visible = signalling and side < 0
	car.rig.right.visible = signalling and side > 0
	return travel

func _next_turn(car: Car) -> int:
	if car.rig == null:
		return car.route.get(car.lane, -1)
	if car.cycle_home >= 0:
		if car.lane == car.cycle_home:
			return car.cycle_departure
		return graph.return_route(car.cycle_home).get(car.lane, -1)
	return _choose_turn(car.lane)

func _follow_snapshot(car: Car, lane: int, station: float) -> Vector2:
	for row: Dictionary in _lane_snapshot.get(lane, []):
		if row.id == car.id or row.s <= station:
			continue
		var clear := maxf(0.0, row.rear - station - car.length * .5 - car.clearance)
		var target: float = row.speed + (clear - car.speed * car.reaction) * .62
		return Vector2(maxf(0.0, target) if row.speed > .25 else _brake_for(clear), clear)
	return Vector2(INF, INF)

func _plan_pass(car: Car, changes: Array[Car]) -> void:
	if not car.passing or car.in_turn or car.reserved or car.destination_lane >= 0 or car.release_at >= 0.0:
		return
	var lane := graph.lanes[car.lane]
	if lane.gate - car.s < maxf(14.0, car.speed * 2.0):
		return
	var follow := _follow_snapshot(car, car.lane, car.s)
	if follow.x >= minf(car.rider_limit, lane.speed * car.pace) - 1.0:
		return
	for neighbor: int in lane.neighbors:
		if not car.route.has(neighbor):
			continue
		var station := graph.parallel_station(car.lane, neighbor, car.s)
		var clear := true
		for row: Dictionary in _lane_snapshot.get(neighbor, []):
			var offset: float = row.s - station + (row.speed - car.speed) * 1.25
			var padding: float = (row.front - row.rear + car.length) * .5 + car.clearance
			if row.s > station and row.rear - station < maxf(25.0, car.speed * 2.6) \
					and row.speed < minf(car.rider_limit, lane.speed * car.pace) - 2.0:
				clear = false
				break
			if minf(row.s - station, offset) < padding + car.speed * .45 \
					and maxf(row.s - station, offset) > -padding - row.speed * .65:
				clear = false
				break
		for other: Car in changes:
			if other != car and (other.destination_lane == neighbor or other.lane == neighbor) \
					and other.body.global_position.distance_squared_to(car.body.global_position) < 14.0 ** 2:
				clear = false
		if not clear:
			continue
		car.destination_lane = neighbor
		for sample in range(1, 6):
			var part := float(sample) / 5.0
			var along := car.s + minf(follow.y, maxf(3.5, car.speed * 1.25) * part)
			var at := _change_position(car, along, part)
			if _sweep_fraction(car, at, lane.path.direction(along), 3) < .999:
				clear = false
				break
		if clear:
			changes.append(car)
			return
		car.destination_lane = -1

func _change_position(car: Car, station: float, part: float) -> Vector3:
	var old := graph.lanes[car.lane].path
	if car.destination_lane < 0:
		return old.sample(station)
	var next := graph.lanes[car.destination_lane].path
	return old.sample(station).lerp(next.sample(next.map_distance(old, station)), smoothstep(0.0, 1.0, part))

func _rival_clearance(car: Car, travel: float, next_blend: float) -> float:
	if travel < .0001 and next_blend == car.lane_change:
		return 1.0
	var lane := graph.lanes[car.lane]
	var next := car.s + travel
	var path := lane.path
	if car.in_turn:
		var turn := graph.turns[car.turn]
		path = turn.path
		if next > path.length:
			next = graph.lanes[turn.to_lane].start + next - path.length
			path = graph.lanes[turn.to_lane].path
	elif car.reserved and car.release_at < 0.0 and next >= lane.gate:
		path = graph.turns[car.turn].path
		next -= lane.gate
	var at := path.sample(next)
	if path == lane.path and car.destination_lane >= 0:
		at = _change_position(car, next, next_blend)
	return _sweep_fraction(car, at, path.direction(next), 3)

func _sweep_fraction(car: Car, at: Vector3, forward: Vector3, mask := 1) -> float:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _sweep
	query.collision_mask = mask
	query.exclude = [(car.body as CollisionObject3D).get_rid()]
	var origin := car.body.global_position
	query.transform = Transform3D(Basis.looking_at(forward), origin + Vector3.UP * .68)
	query.motion = at - origin
	var space := get_world_3d().direct_space_state
	var cast := space.cast_motion(query)
	if cast.size() < 2 or cast[0] < .999:
		return cast[0] if not cast.is_empty() else 0.0
	query.transform.origin = at + Vector3.UP * .68
	query.motion = Vector3.ZERO
	return 1.0 if space.intersect_shape(query, 1).is_empty() else 0.0

func _may_reserve(car: Car, turn: Network.Turn, lamp: Lamp, stop_distance: float) -> bool:
	if lamp == Lamp.RED or (lamp == Lamp.YELLOW and stop_distance > car.speed ** 2 / (2.0 * 4.7) - .10):
		return false
	if _pedestrian_queue.has(turn.node) or _crossers.has(turn.node):
		return false
	if graph.lanes[car.lane].last.stop and not graph.nodes[turn.node].signaled and car.stopped < .85:
		return false
	if _gis and graph.lanes[car.lane].last.stop and not graph.nodes[turn.node].signaled:
		for arm: Network.Arm in graph.nodes[turn.node].arms:
			if arm.stop:
				continue
			for index: int in arm.inbound:
				var gate := graph.lanes[index].gate
				for row: Dictionary in _lane_snapshot.get(index, []):
					if row.speed > .5 and row.front <= gate + 1.0 \
							and gate - row.front < maxf(5.0, row.speed * 2.0):
						return false
	if not _exit_has_room(turn, car, car.length + MIN_GAP):
		return false
	for other: Car in _reservations.get(turn.node, []):
		if _paths_conflict(car.turn, other.turn):
			return false
	if turn.side < 0 and car.waiting < 5.0 and not graph.lanes[car.lane].last.stop:
		var lane := graph.lanes[car.lane]
		for arm: Network.Arm in graph.nodes[turn.node].arms:
			if lane.last.outward.dot(arm.outward) > -.75:
				continue
			for index: int in arm.inbound:
				if _gis:
					for row: Dictionary in _lane_snapshot.get(index, []):
						if row.turn >= 0 and row.entering and graph.turns[row.turn].side >= 0 \
								and graph.lanes[index].gate - row.front < maxf(9.0, row.speed * 1.3) \
								and _paths_conflict(car.turn, row.turn):
							return false
					continue
				for other: Car in _occupancy.get(index, []):
					if other.turn >= 0 and other.release_at < 0.0 and graph.turns[other.turn].side >= 0 \
							and graph.lanes[index].gate - other.s < maxf(9.0, other.speed * 1.3) \
							and _paths_conflict(car.turn, other.turn):
						return false
	return true

func _exit_has_room(turn: Network.Turn, car: Car, clearance: float) -> bool:
	var start := graph.lanes[turn.to_lane].start
	if _gis:
		if _exit_claims.get(turn.to_lane, car) != car:
			return false
		for row: Dictionary in _lane_snapshot.get(turn.to_lane, []):
			if row.id != car.id and row.front > start and row.rear < start + car.length * .5 + clearance:
				return false
		return true
	for other: Car in _occupancy.get(turn.to_lane, []):
		if other != car and not other.in_turn and other.lane == turn.to_lane \
				and other.s - other.rig.length * .5 < start + car.rig.length * .5 + clearance:
			return false
	return true

func _paths_conflict(first: int, second: int) -> bool:
	var a := graph.turns[first]
	var b := graph.turns[second]
	if a.from_lane == b.from_lane or a.to_lane == b.to_lane:
		return true
	var key := Vector2i(mini(first, second), maxi(first, second))
	if not _turn_conflicts.has(key):
		var conflict := false
		# Centerlines are sampled about every metre. A wider envelope covers both vehicle sides.
		for p: Vector3 in a.path.points:
			for q: Vector3 in b.path.points:
				if p.distance_squared_to(q) < 2.70 ** 2:
					conflict = true
					break
			if conflict:
				break
		_turn_conflicts[key] = conflict
	return _turn_conflicts[key]

func _choose_turn(index: int) -> int:
	var lane := graph.lanes[index]
	var choices := lane.turns
	if _loop_traffic:
		choices = []
		for edge: int in lane.turns:
			var target := graph.lanes[graph.turns[edge].to_lane]
			if target.in_cycle or (not lane.in_cycle and target.can_reach_cycle):
				choices.append(edge)
	if choices.is_empty():
		return -1
	var total := 0.0
	for turn: int in choices:
		total += graph.turns[turn].weight
	var draw := _rng.randf_range(0.0, total)
	for turn: int in choices:
		draw -= graph.turns[turn].weight
		if draw <= 0.0:
			return turn
	return choices[-1]

func _place_car(car: Car, travel := 0.0) -> void:
	var lane := graph.lanes[car.lane]
	var path := graph.turns[car.turn].path if car.in_turn else lane.path
	var heading := path.direction(car.s, car.length * .38)
	if car.rig == null:
		var at := path.sample(car.s) if car.in_turn else _change_position(car, car.s, car.lane_change)
		if not Network.planar(heading).is_zero_approx():
			car.body.global_transform = Transform3D(Basis.looking_at(heading), at)
		return
	if not Network.planar(heading).is_zero_approx():
		var pavement_lift := graph.roads[lane.first.road].surface
		car.rig.body.global_transform = Art.on_pavement(path.sample(car.s), heading, _ground_height,
			pavement_lift, car.rig.axles, car.rig.half_track)
		car.rig.roll_wheels(travel, heading, path.direction(car.s - car.rig.axles.x, .85))

func _terminal_stop(lane: Network.Lane, car: Car) -> float:
	return maxf(lane.start, lane.gate - car.length * .5 - .28)

func _brake_for(distance: float) -> float:
	return sqrt(maxf(0.0, distance * 2.0 * 3.45))

func _step_person(person: Walker, rider: Vector3, delta: float) -> void:
	var walk := graph.walks[person.sidewalk]
	var distance := person.pace * delta
	if person.crossing >= 0:
		var crossing := graph.crossings[person.crossing]
		distance = _walker_clearance(person, distance)
		person.s += distance * person.direction
		var across := person.s >= crossing.path.length if person.direction > 0.0 else person.s <= 0.0
		if not across:
			_crossers[crossing.node] = _crossers.get(crossing.node, 0) + 1
		else:
			person.sidewalk = crossing.walks.y if person.direction > 0.0 else crossing.walks.x
			walk = graph.walks[person.sidewalk]
			person.s = walk.first if crossing.from_start else walk.last
			person.direction = 1.0 if crossing.from_start else -1.0
			person.crossing = -1
			person.decided = false
	else:
		var edge := walk.last if person.direction > 0.0 else walk.first
		var origin := walk.path.sample(person.s)
		var facing := walk.path.direction(person.s) * person.direction
		var relative := rider - origin
		if absf(relative.y) < 1.7 and relative.dot(facing) > .0 \
				and Network.planar(relative).length_squared() < 1.8 ** 2:
			distance = 0.0
		distance = _walker_clearance(person, distance)
		var before := person.s
		person.s = move_toward(person.s, edge, distance)
		distance = absf(person.s - before)
		if is_equal_approx(person.s, edge):
			var index := walk.crossings.y if person.direction > 0.0 else walk.crossings.x
			if not person.decided:
				person.will_cross = index >= 0 and _rng.randf() < .74
				person.decided = true
			if not person.will_cross:
				person.direction *= -1.0
				person.decided = false
			else:
				var crossing := graph.crossings[index]
				person.waiting += delta
				var signaled := graph.nodes[crossing.node].signaled
				if not signaled and person.waiting >= .8:
					_pedestrian_queue[crossing.node] = true
				var can_walk := _live_phase(crossing.node).z == 1 if signaled else person.waiting >= .8
				if can_walk and not _reservations.has(crossing.node) and _crossing_start_clear(index, person):
					person.crossing = index
					person.direction = 1.0 if crossing.walks.x == person.sidewalk else -1.0
					person.s = 0.0 if person.direction > 0.0 else crossing.path.length
					person.waiting = 0.0
					_crossers[crossing.node] = _crossers.get(crossing.node, 0) + 1
	person.gait = fposmod(person.gait + distance / Art.WALK_STRIDE, 1.0)
	var stride := clampf(distance / maxf(person.pace * delta, .001), 0.0, 1.0)
	person.stride = move_toward(person.stride, stride, delta * 7.0)
	_place_person(person, delta)

func _walker_clearance(person: Walker, distance: float) -> float:
	for other: Walker in _people:
		if other == person or other.direction != person.direction or other.crossing != person.crossing:
			continue
		if person.crossing < 0 and other.sidewalk != person.sidewalk:
			continue
		var gap := (other.s - person.s) * person.direction
		if gap > 0.0:
			distance = minf(distance, maxf(0.0, gap - .82))
	return distance

func _crossing_start_clear(index: int, person: Walker) -> bool:
	var crossing := graph.crossings[index]
	var direction := 1.0 if person.sidewalk == crossing.walks.x else -1.0
	var start := 0.0 if direction > 0.0 else crossing.path.length
	for other: Walker in _people:
		if other.crossing == index and other.direction == direction and absf(other.s - start) < 1.1:
			return false
	return true

func _place_person(person: Walker, delta: float) -> void:
	var path := graph.crossings[person.crossing].path if person.crossing >= 0 else graph.walks[person.sidewalk].path
	var heading := Network.planar(path.direction(person.s, .25)).normalized() * person.direction
	if not heading.is_zero_approx():
		var side_offset := .34
		if person.crossing < 0:
			var walk := graph.walks[person.sidewalk]
			side_offset *= smoothstep(0.0, 1.8, minf(person.s - walk.first, walk.last - person.s))
		var at := path.sample(person.s) + heading.cross(Vector3.UP) * side_offset
		person.rig.body.global_transform = Transform3D(Basis.looking_at(heading), at)
	person.rig.pose(person.gait, person.stride, delta)

func _lamp(index: int, axis: int) -> Lamp:
	if not graph.nodes[index].signaled:
		return Lamp.GREEN
	var phase := _live_phase(index)
	return (phase.x if axis == 0 else phase.y) as Lamp

func _live_phase(index: int) -> Vector3i:
	if not _phase.has(index):
		var node := graph.nodes[index]
		var walk_lane := WALK_SECONDS + node.walk_clearance if node.walk_clearance > 0.0 else 0.0
		var time := fposmod(_clock + node.phase_offset, 2.0 * AXIS_SECONDS + walk_lane)
		if time >= 2.0 * AXIS_SECONDS:
			_phase[index] = Vector3i(Lamp.RED, Lamp.RED, int(time < 2.0 * AXIS_SECONDS + WALK_SECONDS))
		else:
			var state := Vector3i(Lamp.RED, Lamp.RED, 0)
			var axis := int(time >= AXIS_SECONDS)
			var t := fposmod(time, AXIS_SECONDS)
			state[axis] = Lamp.GREEN if t < GREEN_SECONDS else (Lamp.YELLOW if t < GREEN_SECONDS + AMBER_SECONDS else Lamp.RED)
			_phase[index] = state
	var phase := _phase[index]
	return Vector3i(Lamp.RED, Lamp.RED, phase.z) if _crossers.has(index) else phase

func _stream(rider: Vector3, first_scan: bool) -> void:
	var looping := 0
	for i in range(_cars.size() - 1, -1, -1):
		var car := _cars[i]
		if car.cycle_home >= 0:
			looping += 1
		elif not (_loop_traffic and graph.lanes[car.lane].in_cycle) and not (_gis and (car.in_turn or car.release_at >= 0.0)) \
				and not _near(car.rig.body.global_position, rider, CAR_RADIUS + 60.0, 62.0):
			_retire_car(i)
	for i in range(_people.size() - 1, -1, -1):
		if not _near(_people[i].rig.body.global_position, rider, PEOPLE_RADIUS + 47.0, 30.0):
			_retire_person(i)
	var cell := graph.cell_at(rider)
	var camera := get_viewport().get_camera_3d()
	var cars_to_spawn: Array[Network.Spawn] = []
	var loop_slots: Array[Network.Spawn] = []
	var people_to_spawn: Array[Network.Spawn] = []
	var signals: Array[int] = []
	var signs: Array[int] = []
	for x in range(cell.x - 3, cell.x + 4):
		for z in range(cell.y - 3, cell.y + 4):
			var bucket: Network.Cell = graph.cells.get(Vector2i(x, z))
			if bucket == null:
				continue
			for slot: Network.Spawn in bucket.cars:
				var lane := graph.lanes[slot.track]
				if _loop_traffic and not lane.can_reach_cycle:
					continue
				var distance := Network.planar(slot.at - rider).length_squared()
				var radius := CAR_RADIUS * (.77 if graph.lanes[slot.track].urban else 1.0)
				if distance >= 50.0 ** 2 and distance <= radius ** 2 and absf(slot.at.y - rider.y) < 44.0 \
						and not Art.in_near_view(camera, slot.at, distance):
					if _loop_traffic and lane.in_cycle:
						loop_slots.append(slot)
					else:
						cars_to_spawn.append(slot)
			for slot: Network.Spawn in bucket.people:
				if _near(slot.at, rider, PEOPLE_RADIUS, 25.0) and Network.planar(slot.at - rider).length_squared() >= 24.0 ** 2:
					people_to_spawn.append(slot)
			for index: int in bucket.signals:
				if _near(graph.nodes[index].at, rider, FIXTURE_RADIUS, 58.0):
					signals.append(index)
			for index: int in bucket.signs:
				if _near(graph.signs[index].at, rider, FIXTURE_RADIUS, 58.0):
					signs.append(index)
	_stream_fixtures(rider, signals, signs)
	var car_budget := mini((9 if first_scan else 3), MAX_CARS - _cars.size())
	var people_budget := mini((6 if first_scan else 2), MAX_PEOPLE - _people.size())
	for attempt in range(mini(loop_slots.size(), car_budget * 14)):
		if car_budget <= 0 or looping >= GIS_LOOP_CARS:
			break
		var slot := _sample_slot(loop_slots, rider)
		if _spawn_car(slot, true):
			looping += 1
			car_budget -= 1
	if _loop_traffic:
		cars_to_spawn.append_array(loop_slots)
		car_budget = mini(car_budget, MAX_CARS - GIS_LOOP_CARS - (_cars.size() - looping))
	for attempt in range(mini(cars_to_spawn.size(), car_budget * 11)):
		if car_budget <= 0 or cars_to_spawn.is_empty():
			break
		var slot := _sample_slot(cars_to_spawn, rider)
		if _spawn_car(slot):
			car_budget -= 1
	for attempt in range(mini(people_to_spawn.size(), people_budget * 9)):
		if people_budget <= 0 or people_to_spawn.is_empty():
			break
		var slot := _sample_slot(people_to_spawn, rider)
		if _spawn_person(slot):
			people_budget -= 1

func _sample_slot(slots: Array[Network.Spawn], rider: Vector3) -> Network.Spawn:
	# A small random sample gives local activity without concentrating every spawn on one approach.
	var choice := _rng.randi_range(0, slots.size() - 1)
	for i in range(2):
		var alternative := _rng.randi_range(0, slots.size() - 1)
		if slots[alternative].at.distance_squared_to(rider) < slots[choice].at.distance_squared_to(rider):
			choice = alternative
	var result := slots[choice]
	slots[choice] = slots[-1]
	slots.pop_back()
	return result

func _spawn_car(slot: Network.Spawn, resident := false) -> bool:
	var lane := graph.lanes[slot.track]
	var spacing := 18.0 if lane.urban else 29.0
	for other: Car in _cars:
		if other.lane == slot.track and not other.in_turn and absf(other.s - slot.s) < spacing:
			return false
		if other.rig.body.global_position.distance_squared_to(slot.at) < 3.0 ** 2:
			return false
		if _gis and other.lane in lane.neighbors and not other.in_turn \
				and absf(graph.parallel_station(other.lane, slot.track, other.s) - slot.s) < 9.0:
			return false
	if _gis and (_exit_claims.has(slot.track) or _rivals.any(func(car: Car) -> bool:
			return car.body.global_position.distance_squared_to(slot.at) < 12.0 ** 2)):
		return false
	var car := Car.new()
	car.rig = _art.vehicle(self, _cars.size()) if _idle_cars.is_empty() else _idle_cars.pop_back()
	car.id = _next_id
	_next_id += 1
	car.body = car.rig.body
	car.length = car.rig.length
	car.width = car.rig.width
	car.lane = slot.track
	car.s = slot.s
	car.pace = _rng.randf_range(.79, .995)
	car.speed = lane.speed * car.pace * _rng.randf_range(.70, .95)
	car.turn = _choose_turn(car.lane)
	if resident:
		car.cycle_home = car.lane
		car.cycle_departure = car.turn
	car.rig.reset_visuals()
	_place_car(car)
	car.rig.body.reset_physics_interpolation()
	car.rig.body.show()
	car.rig.body.collision_layer = 1
	_cars.append(car)
	return true

func _spawn_person(slot: Network.Spawn) -> bool:
	for other: Walker in _people:
		if other.rig.body.global_position.distance_squared_to(slot.at) < 6.0 ** 2:
			return false
	var person := Walker.new()
	person.rig = _art.person(self, _people.size()) if _idle_people.is_empty() else _idle_people.pop_back()
	person.sidewalk = slot.track
	person.s = slot.s
	person.direction = 1.0 if _rng.randf() < .5 else -1.0
	person.pace = _rng.randf_range(1.19, 1.54)
	person.gait = _rng.randf()
	_place_person(person, 0.0)
	person.rig.body.reset_physics_interpolation()
	person.rig.body.show()
	(person.rig.body as AnimatableBody3D).collision_layer = 1
	_people.append(person)
	return true

func _stream_fixtures(rider: Vector3, signals: Array[int], signs: Array[int]) -> void:
	# Bias toward fixtures already active to avoid flicker on the distance boundary.
	signals.sort_custom(func(a: int, b: int) -> bool: return (graph.nodes[a].at.distance_to(rider) - (22.0 if _signals.has(a) else 0.0)) \
		< (graph.nodes[b].at.distance_to(rider) - (22.0 if _signals.has(b) else 0.0)))
	signs.sort_custom(func(a: int, b: int) -> bool: return (graph.signs[a].at.distance_to(rider) - (22.0 if _limit_signs.has(a) else 0.0)) \
		< (graph.signs[b].at.distance_to(rider) - (22.0 if _limit_signs.has(b) else 0.0)))
	signals.resize(mini(signals.size(), MAX_SIGNALS))
	signs.resize(mini(signs.size(), MAX_LIMIT_SIGNS))
	for index: int in _signals.keys():
		if index not in signals:
			_signals[index].root.hide()
			_signals.erase(index)
			_last_phase.erase(index)
	for index: int in _limit_signs.keys():
		if index not in signs:
			_discard_fixture(_limit_signs[index])
			_limit_signs.erase(index)
	for index: int in signals:
		if not _signals.has(index):
			_signals[index] = _junction_cache[index]
			_signals[index].root.show()
	for index: int in signs:
		if not _limit_signs.has(index):
			_limit_signs[index] = _art.limit_sign(self, graph.signs[index])

func _discard_fixture(fixture: Node3D) -> void:
	fixture.hide()
	fixture.queue_free()

func _near(at: Vector3, rider: Vector3, radius: float, elevation: float) -> bool:
	return absf(at.y - rider.y) < elevation and Network.planar(at - rider).length_squared() < radius * radius

func _release(car: Car) -> void:
	if car.reserved:
		var node := graph.turns[car.turn].node
		var exit := graph.turns[car.turn].to_lane
		if _exit_claims.get(exit) == car:
			_exit_claims.erase(exit)
		_reservations[node].erase(car)
		if _reservations[node].is_empty():
			_reservations.erase(node)
	car.reserved = false
	car.release_at = -1.0

func _retire_car(index: int) -> void:
	var car := _cars[index]
	_release(car)
	if _occupancy.has(car.lane):
		_occupancy[car.lane].erase(car)
	car.rig.body.collision_layer = 0
	car.rig.body.hide()
	_idle_cars.append(car.rig)
	_cars.remove_at(index)

func _retire_person(index: int) -> void:
	var person := _people[index]
	(person.rig.body as AnimatableBody3D).collision_layer = 0
	person.rig.body.hide()
	_idle_people.append(person.rig)
	_people.remove_at(index)

func _clear_active() -> void:
	for car: Car in _rivals:
		_release(car)
	_rivals.clear()
	_exit_claims.clear()
	_lane_snapshot = {}
	for i in range(_cars.size() - 1, -1, -1):
		_retire_car(i)
	for i in range(_people.size() - 1, -1, -1):
		_retire_person(i)
	for fixture: Art.SignalFixture in _signals.values():
		fixture.root.hide()
	for sign: Node3D in _limit_signs.values():
		_discard_fixture(sign)
	_signals.clear()
	_limit_signs.clear()
	_last_phase.clear()
	_occupancy.clear()
	_phase.clear()
	_crossers.clear()
	_pedestrian_queue.clear()
	_refresh_in = 0.0
	_last_rider = Vector3.INF
