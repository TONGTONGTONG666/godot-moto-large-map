extends RefCounted

const RoadMap = preload("res://scripts/coast_route_map.gd")
const UPDATE_SECONDS := .18
const OFF_ROUTE_METRES := 22.0

var road_map: RoadMap
var destination: Dictionary = {}
var route := PackedVector3Array()
var revision := 0
var remaining := 0.0
var instruction := ""
var result := ""
var trip_name := ""
var trip_points: Array[Dictionary] = []
var leg := 0
var _elapsed := 0.0
var _travel := 0.0
var _suffix := PackedFloat32Array()
var _turns: Array[Dictionary] = []
var _segment := 0
var _clock := 0.0
var _off_route := 0.0

func start(at: Vector3, target: Dictionary) -> bool:
	var path := _path(at, target)
	if path.is_empty():
		return false
	clear()
	destination = target
	_use_path(path)
	return true

func start_trip(at: Vector3, title: String, points: Array[Dictionary]) -> bool:
	if points.is_empty() or not start(at, points[0]):
		return false
	trip_points = points.duplicate()
	trip_name = title
	return true

func preview_trip(points: Array[Dictionary]) -> PackedVector3Array:
	# Begin at the first stop. Connecting ride to the start would hide the shape
	# of a local itinerary when it is viewed from across the map.
	var path := PackedVector3Array()
	for index: int in range(1,points.size()):
		var segment := _path(points[index-1].at, points[index])
		if segment.is_empty():
			return PackedVector3Array()
		path.append_array(segment)
	return path

func active() -> bool:
	return not destination.is_empty()

func clear() -> void:
	destination = {}
	route.clear()
	revision += 1
	trip_points.clear()
	trip_name = ""
	instruction = ""
	result = ""
	remaining = 0.0
	leg = 0
	_elapsed = 0.0
	_travel = 0.0

func refresh(at: Vector3) -> void:
	if active():
		var path := _path(at, destination)
		if not path.is_empty():
			_use_path(path)

func step(delta: float, at: Vector3, heading: Vector3, speed: float, traveled: float) -> String:
	if not active():
		return ""
	_elapsed += delta
	_travel += traveled
	var target: Vector3 = route[-1] if not route.is_empty() else destination.at
	var stop_required := bool(destination.get("requires_stop", false)) or not trip_points.is_empty()
	var near := _horizontal(at).distance_squared_to(_horizontal(target)) < (
		100.0 if not stop_required else 81.0) and absf(at.y-target.y) < 5.0
	# The fare terminal holds its destination until the passenger is handed off.
	if near and bool(destination.get("requires_stop", false)):
		instruction = "进入青色车位停稳 · A 下客"
		remaining = _horizontal(at).distance_to(_horizontal(target))
		return ""
	if near and (not stop_required or speed < 6.0):
		return _arrive(at)
	_clock -= delta
	if _clock > 0.0:
		return ""
	_clock = UPDATE_SECONDS
	if route.size() < 2:
		return ""
	var pos := _horizontal(at)
	var closest := Vector2.ZERO
	var best := INF
	var elevation := 0.0
	var on_segment := _segment
	# Search locally in route order to avoid jumping to a nearby hairpin.
	for index: int in range(maxi(0, _segment-5), mini(route.size()-1, _segment+48)):
		var a := _horizontal(route[index])
		var edge := _horizontal(route[index+1])-a
		var fraction := clampf((pos-a).dot(edge)/maxf(edge.length_squared(), .0001), 0., 1.)
		var foot := a+edge*fraction
		var dy := at.y-lerpf(route[index].y, route[index+1].y, fraction)
		var score := pos.distance_squared_to(foot)+dy*dy*.8
		if score < best:
			best = score
			closest = foot
			on_segment = index
			elevation = dy
	var cross_track := pos.distance_to(closest)
	if cross_track > OFF_ROUTE_METRES or absf(elevation) > 8.0:
		_off_route += UPDATE_SECONDS
		instruction = "正在重新规划"
		if _off_route >= .54:
			_off_route = 0.0
			refresh(at)
			instruction = "驶回高亮路线"
		return ""
	_off_route = 0.0
	_segment = on_segment
	var distance_left := _suffix[_segment+1]+closest.distance_to(_horizontal(route[_segment+1]))
	remaining = distance_left + cross_track
	var ahead := _horizontal(route[mini(route.size()-1, _segment+5)])-closest
	if near and not trip_points.is_empty():
		instruction = "减速停靠 · %d / %d" % [leg+1, trip_points.size()]
	elif cross_track <= 12.0 and ahead.length_squared() > 16.0 and _horizontal(heading).dot(ahead.normalized()) < -.45:
		instruction = "当前方向相反 · 找安全位置调头"
	elif distance_left < 60.0:
		instruction = "前方 %s 抵达" % distance_text(distance_left)
	else:
		instruction = "沿高亮路线行驶"
		for turn: Dictionary in _turns:
			var metres := distance_left - float(turn.left)
			if metres >= 8.0:
				if metres < 360.0:
					instruction = "%s 后 %s" % [distance_text(metres), turn.text]
				break
	return ""

func _arrive(at: Vector3) -> String:
	var reached: String = destination.title
	if not trip_points.is_empty() and leg+1 < trip_points.size():
		var next := trip_points[leg+1]
		var path := _path(at, next)
		if path.is_empty():
			clear()
			return "抵达 %s · 下一站暂无可行路线" % reached
		leg += 1
		destination = next
		_use_path(path)
		return "已到 %s · 下一站 %s" % [reached, next.title]
	var completion := "已抵达 · "+reached
	if not trip_points.is_empty():
		completion = "%s完成 · %d 站 / %s / %d 分 %02d 秒" % [
			trip_name, trip_points.size(), distance_text(_travel), int(_elapsed/60.0), int(_elapsed)%60]
	clear()
	result = completion
	return completion

func _path(at: Vector3, target: Dictionary) -> PackedVector3Array:
	if road_map == null or target.is_empty():
		return PackedVector3Array()
	var access: PackedVector3Array = target.get("access", PackedVector3Array())
	if not access.is_empty() and int(target.get("road", -1)) >= 0:
		return road_map.path(at, target.road, access)
	var finish: Dictionary = target.get("snap", {})
	if finish.is_empty():
		finish = road_map.snap(target.at)
	return road_map.path_between(road_map.snap(at), finish)

func _use_path(path: PackedVector3Array) -> void:
	route = path
	revision += 1
	_segment = 0
	_clock = 0.0
	_off_route = 0.0
	_suffix.resize(path.size())
	_suffix[-1] = 0.0
	for index: int in range(path.size()-2, -1, -1):
		_suffix[index] = _suffix[index+1]+_horizontal(path[index]).distance_to(_horizontal(path[index+1]))
	remaining = _suffix[0]
	instruction = "沿高亮路线行驶"
	_turns.clear()
	var before := 0
	var after := 1
	var last_turn := INF
	for index: int in range(1, path.size()-1):
		while before < index-1 and _suffix[before+1]-_suffix[index] >= 13.0:
			before += 1
		after = maxi(after, index+1)
		while after < path.size()-1 and _suffix[index]-_suffix[after] < 13.0:
			after += 1
		if last_turn-_suffix[index] < 42.0 or _suffix[index] < 15.0:
			continue
		var incoming := _horizontal(path[index]-path[before])
		var outgoing := _horizontal(path[after]-path[index])
		var angle := incoming.angle_to(outgoing)
		if absf(angle) >= .61:
			_turns.append({"left": _suffix[index],
				"text": ("右转" if angle > 0.0 else "左转")})
			last_turn = _suffix[index]

static func distance_text(metres: float) -> String:
	if metres >= 1000.0:
		return "%.1f km" % (metres/1000.0)
	return "%d m" % (roundi(metres/5.0)*5)

static func _horizontal(at: Vector3) -> Vector2:
	return Vector2(at.x, at.z)
